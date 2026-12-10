import AppKit
import MetalKit

enum AtlasError: LocalizedError {
    case unavailable(String)
    var errorDescription: String? {
        if case .unavailable(let message) = self { return message }
        return nil
    }
}

/// Both the preview and the actual screen saver use this renderer. The shared
/// parametric geometry, crisp strokes and fading history stay on the GPU.
final class AtlasRenderer {
    let device: MTLDevice
    var settings: AtlasSettings
    private var journey: AtlasJourney
    var seed: UInt64 { journey.seed }
    var elapsed: Double { journey.elapsed }
    var shapeElapsed: Double { journey.shapeElapsed }
    private(set) var frameCount = 0
    private(set) var completedCursor: AtlasJourneyCursor
    private var generation = 0
    private var completedSequence = 0
    private(set) var renderFailure: Error?
    var failureHandler: ((Error) -> Void)?
    /// Called on the main thread, including errors delivered by Metal.
    func recordGPUFailure(_ error: Error) {
        guard renderFailure == nil else { return }
        renderFailure = error
        failureHandler?(error)
    }
    func invalidateLocalTime() { localTime.minuteID = Int64.min; frozenUniforms = nil }
    private let queue: MTLCommandQueue
    private let advance: MTLComputePipelineState
    private let fade: MTLRenderPipelineState
    private let lines: MTLRenderPipelineState
    private let display: MTLRenderPipelineState
    private let bloomExtract: MTLRenderPipelineState
    private let bloomBlur: MTLRenderPipelineState
    private let black: MTLTexture
    private let segments: MTLBuffer
    private var textures: [MTLTexture] = []
    private var bloomTextures: [MTLTexture] = []
    private var textureIndex = 0
    private var needsClear = true
    private struct FrozenKey: Equatable {
        let width: Int, height: Int
        let backing: Double
        let settings: AtlasSettings
        let minute: Int64
        let referenceCircle: Bool
    }
    private var frozenUniforms: (key: FrozenKey,value: AtlasUniforms)?
    private var localTime = AtlasLocalTime(date: Date())
    private let available = DispatchSemaphore(value: 2)

    init(settings: AtlasSettings = .load(), seed: UInt64 = .random(in: 1...UInt64.max), elapsed: Double = 0, shapeElapsed: Double? = nil) throws {
        guard AtlasJourneyTime.isValid(elapsed),AtlasJourneyTime.isValid(shapeElapsed ?? elapsed) else {
            throw AtlasError.unavailable("Uložená pozice kresby má neplatný čas. Původní data zůstala zachována.")
        }
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw AtlasError.unavailable("Metal není na tomto počítači dostupný.")
        }
        self.device = device; self.queue = queue; self.settings = settings.validated
        self.journey = AtlasJourney(seed: seed, elapsed: elapsed, shapeElapsed: shapeElapsed)
        self.completedCursor = AtlasJourneyCursor(seed: seed,elapsed: elapsed,shapeElapsed: shapeElapsed ?? elapsed)
        let library = try device.makeLibrary(source: AtlasShaders.source, options: nil)
        guard let kernel = library.makeFunction(name: "advance") else {
            throw AtlasError.unavailable("Výpočet kresby se nepodařilo připravit.")
        }
        advance = try device.makeComputePipelineState(function: kernel)
        func pipeline(vertex: String, fragment: String, format: MTLPixelFormat, additive: Bool = false) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.colorAttachments[0].pixelFormat = format
            if additive {
                d.colorAttachments[0].isBlendingEnabled = true
                d.colorAttachments[0].sourceRGBBlendFactor = .one
                d.colorAttachments[0].destinationRGBBlendFactor = .one
                d.colorAttachments[0].sourceAlphaBlendFactor = .zero
                d.colorAttachments[0].destinationAlphaBlendFactor = .one
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }
        fade = try pipeline(vertex: "fullVertex", fragment: "fadeFragment", format: .rgba16Float)
        lines = try pipeline(vertex: "lineVertex", fragment: "lineFragment", format: .rgba16Float, additive: true)
        display = try pipeline(vertex: "fullVertex", fragment: "displayFragment", format: .bgra8Unorm)
        bloomExtract = try pipeline(vertex: "fullVertex", fragment: "bloomExtract", format: .rgba16Float)
        bloomBlur = try pipeline(vertex: "fullVertex", fragment: "bloomBlur", format: .rgba16Float)
        guard let segments = device.makeBuffer(length: (288 * 8 * AtlasField.strandCount+AtlasChristmas.decorationCount) * 32 * 2, options: .storageModePrivate) else {
            throw AtlasError.unavailable("Paměť pro kresbu se nepodařilo vytvořit.")
        }
        self.segments = segments
        let empty = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,width: 1,height: 1,mipmapped: false)
        empty.usage = .shaderRead; empty.storageMode = .shared
        guard let black = device.makeTexture(descriptor: empty) else {
            throw AtlasError.unavailable("Texturu pro světelné efekty se nepodařilo vytvořit.")
        }
        let zeros = [UInt16](repeating: 0,count: 4)
        zeros.withUnsafeBytes { black.replace(region: MTLRegionMake2D(0,0,1,1),mipmapLevel: 0,withBytes: $0.baseAddress!,bytesPerRow: 8) }
        self.black = black
    }

    private func prepareBloom(width: Int,height: Int) throws {
        let w = max(1,(width+3)/4), h = max(1,(height+3)/4)
        guard bloomTextures.first?.width != w || bloomTextures.first?.height != h else { return }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,width: w,height: h,mipmapped: false)
        d.usage = [.shaderRead,.renderTarget]; d.storageMode = .private
        let allocated = (0..<4).compactMap { _ in device.makeTexture(descriptor: d) }
        guard allocated.count == 4 else { throw AtlasError.unavailable("Paměť pro světelnou záři se nepodařilo vytvořit.") }
        bloomTextures = allocated
    }

    private func bloomPass(command: MTLCommandBuffer,source: MTLTexture,target: MTLTexture,
                           pipeline: MTLRenderPipelineState,step: SIMD2<Float>? = nil) throws -> Bool {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { throw AtlasError.unavailable("GPU nemohlo připravit vykreslovací průchod.") }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(source,index: 0)
        if var step { encoder.setFragmentBytes(&step,length: MemoryLayout<SIMD2<Float>>.stride,index: 0) }
        encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 3)
        encoder.endEncoding()
        return true
    }

    private func prepare(width: Int, height: Int) throws {
        guard textures.first?.width != width || textures.first?.height != height else { return }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]; descriptor.storageMode = .private
        guard let a = device.makeTexture(descriptor: descriptor), let b = device.makeTexture(descriptor: descriptor) else {
            throw AtlasError.unavailable("Obrazovou paměť se nepodařilo vytvořit.")
        }
        textures = [a,b]; textureIndex = 0; needsClear = true
    }

    func showClockNow() { frozenUniforms = nil; journey.showClockNow(settings: settings) }

    func showChristmasNow() { frozenUniforms = nil; journey.showChristmasNow() }

    func restart() {
        frozenUniforms = nil
        journey = AtlasJourney(seed: .random(in: 1...UInt64.max))
        completedCursor = AtlasJourneyCursor(seed: seed,elapsed: elapsed,shapeElapsed: shapeElapsed)
        generation += 1; completedSequence = 0
        needsClear = true
    }

    @discardableResult
    func render(target: MTLTexture, delta: Double, backing: Double = 1,
                drawable: CAMetalDrawable? = nil, wait: Bool = false, referenceCircle: Bool = false,
                clockPreview: (instant: Date, showsDate: Bool, blend: Float)? = nil,
                christmasPreview: (age: Double, blend: Float)? = nil,
                powerClock: AtlasPowerFrame? = nil,powerFrameInterval: Double = 1.0/30) throws -> Bool {
        if let renderFailure { throw renderFailure }
        guard available.wait(timeout: wait ? .now()+5 : .now()) == .success else {
            if wait { throw AtlasError.unavailable("GPU neodpovědělo včas.") }
            return false
        }
        var submitted = false
        defer { if !submitted { available.signal() } }
        try prepare(width: target.width, height: target.height)
        guard let command = queue.makeCommandBuffer() else { throw AtlasError.unavailable("GPU nemohlo připravit příkazový buffer.") }
        let appearance = settings.validated
        let now = Date()
        let minute = Int64(floor(now.timeIntervalSince1970/60))
        if localTime.minuteID != minute { localTime = AtlasLocalTime(date: now) }
        var nextJourney = journey
        let frozenKey = FrozenKey(width: target.width,height: target.height,backing: backing,
                                  settings: appearance,minute: localTime.minuteID,referenceCircle: referenceCircle)
        let canCache = powerClock != nil && clockPreview == nil && christmasPreview == nil
        var uniforms: AtlasUniforms
        if canCache, let cached = frozenUniforms, cached.key == frozenKey {
            uniforms = cached.value
        } else {
            uniforms = nextJourney.frame(delta: powerClock == nil ? delta : 0,width: target.width,height: target.height,
                                         backing: backing,appearance: appearance,localTime: localTime,
                                         referenceCircle: referenceCircle,
                                         clockPreview: clockPreview.map { (AtlasLocalTime(date: $0.instant),$0.showsDate,$0.blend) },
                                         christmasPreview: christmasPreview)
            frozenUniforms = canCache ? (frozenKey,uniforms) : nil
        }
        // Battery playback is an overlay on a frozen copy of the journey.
        // Its schedulers and saved cursor never advance during the clock scene.
        let clockOnly = powerClock?.blend == 1
        if let powerClock {
            let b = powerClock.blend
            uniforms.clock = SIMD4(uniforms.clock.x+(1-uniforms.clock.x)*b,
                                   uniforms.clock.y*(1-b),powerClock.glyphBlend,
                                   uniforms.clock.w*(1-b))
            uniforms.clockDigits = powerClock.digits
            uniforms.morph.z = powerClock.flutterPhase
            uniforms.christmas *= 1-b
            uniforms.viewport.w = Float(powerFrameInterval)
        }
        // Normalize the energy relative to the 30 FPS look. During the clock
        // morph the journey is frozen, but the history still uses wall time.
        var energyGain: Float = 1
        if uniforms.viewport.w>0 {
            var trail = Double(uniforms.style.y)
            trail += (min(trail,0.25)-trail)*Double(uniforms.clock.x)
            trail += (min(trail,0.08)-trail)*Double(uniforms.christmas.x)
            let referenceDeposit = -expm1(-Double(Float(1.0/30))/trail)
            if clockOnly {
                // A fully formed clock creates its steady light in one draw.
                energyGain = Float(1/referenceDeposit)
            } else {
                energyGain = Float(-expm1(-Double(uniforms.viewport.w)/trail)/referenceDeposit)
            }
        }
        let figureCount = appearance.density*8*AtlasField.strandCount
        let echo = clockOnly && (powerClock?.teleport ?? -1)>=0
        let segmentCount = figureCount+(echo ? figureCount : 0)+(uniforms.christmas.x>0 ? AtlasChristmas.decorationCount : 0)
        var powerGPU = (SIMD4<Float>.zero,SIMD4<Float>.zero)
        if let powerClock {
            let aspect = Float(target.width)/Float(target.height)
            let source = AtlasPersistentClock.screenOffset(for: powerClock.position,aspect: aspect)
            let destination = AtlasPersistentClock.screenOffset(for: powerClock.destination,aspect: aspect)
            powerGPU.0 = SIMD4(source.x,source.y,powerClock.teleport,powerClock.blend)
            powerGPU.1 = SIMD4(destination.x,destination.y,echo ? 1 : 0,0)
        }
        let byteCount = MemoryLayout<AtlasUniforms>.stride
        let drawsGeometry = uniforms.viewport.w > 0 || needsClear
        var history = textures[textureIndex]
        if drawsGeometry {
            guard let compute = command.makeComputeCommandEncoder() else { throw AtlasError.unavailable("GPU nemohlo připravit výpočet vláken.") }
            compute.setComputePipelineState(advance)
            compute.setBuffer(segments, offset: 0, index: 0)
            compute.setBytes(&uniforms, length: byteCount, index: 1)
            withUnsafeBytes(of: &powerGPU) { compute.setBytes($0.baseAddress!,length: $0.count,index: 2) }
            let group = advance.threadExecutionWidth
            compute.dispatchThreadgroups(MTLSize(width: (segmentCount+group-1)/group, height: 1, depth: 1),
                                         threadsPerThreadgroup: MTLSize(width: group, height: 1, depth: 1))
            compute.endEncoding()
            let destination = textures[1-textureIndex]
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = destination
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,1)
            guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { throw AtlasError.unavailable("GPU nemohlo připravit vykreslovací průchod.") }
            if !needsClear && !clockOnly {
                encoder.setRenderPipelineState(fade)
                encoder.setFragmentTexture(history, index: 0)
                encoder.setFragmentBytes(&uniforms, length: byteCount, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            encoder.setRenderPipelineState(lines)
            encoder.setVertexBuffer(segments, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: byteCount, index: 1)
            encoder.setFragmentBytes(&uniforms, length: byteCount, index: 0)
            encoder.setFragmentBytes(&energyGain, length: MemoryLayout<Float>.stride, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: segmentCount)
            encoder.endEncoding()
            history = destination
        }
        var near = black, far = black
        if uniforms.tint.z > 0 {
            try prepareBloom(width: target.width,height: target.height)
            let extracted = bloomTextures[0], temporary = bloomTextures[1]
            near = bloomTextures[2]; far = bloomTextures[3]
            // Two Gaussian scales: a close colored halo and a much softer outer
            // radiance. All four textures are quarter-size and reused per frame.
            let scale = max(0.75,Float(backing)*0.7)
            let dx = scale/Float(near.width), dy = scale/Float(near.height)
            guard try bloomPass(command: command,source: history,target: extracted,pipeline: bloomExtract),
                  try bloomPass(command: command,source: extracted,target: temporary,pipeline: bloomBlur,step: SIMD2(dx,0)),
                  try bloomPass(command: command,source: temporary,target: near,pipeline: bloomBlur,step: SIMD2(0,dy)),
                  try bloomPass(command: command,source: near,target: temporary,pipeline: bloomBlur,step: SIMD2(dx*3,0)),
                  try bloomPass(command: command,source: temporary,target: far,pipeline: bloomBlur,step: SIMD2(0,dy*3)) else { throw AtlasError.unavailable("GPU nemohlo vykreslit záři.") }
        }
        let presentation = MTLRenderPassDescriptor()
        presentation.colorAttachments[0].texture = target
        presentation.colorAttachments[0].loadAction = .dontCare
        presentation.colorAttachments[0].storeAction = .store
        guard let output = command.makeRenderCommandEncoder(descriptor: presentation) else { throw AtlasError.unavailable("GPU nemohlo připravit zobrazení snímku.") }
        output.setRenderPipelineState(display)
        output.setFragmentTexture(history, index: 0)
        output.setFragmentTexture(near, index: 1)
        output.setFragmentTexture(far, index: 2)
        output.setFragmentBytes(&uniforms,length: byteCount,index: 0)
        output.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        output.endEncoding()
        let semaphore = available
        let cursor = AtlasJourneyCursor(seed: nextJourney.seed,elapsed: nextJourney.elapsed,shapeElapsed: nextJourney.shapeElapsed)
        let updatesCursor = drawsGeometry && powerClock == nil
        let submittedGeneration = generation
        let submittedSequence = frameCount+1
        command.addCompletedHandler { [weak self] completed in
            semaphore.signal()
            if completed.status == .error {
                let error = completed.error ?? AtlasError.unavailable("GPU nemohlo dokončit snímek. Vykreslování bylo zastaveno; spusťte aplikaci znovu.")
                DispatchQueue.main.async { self?.recordGPUFailure(error) }
            } else if updatesCursor && !wait {
                DispatchQueue.main.async {
                    guard let self,self.renderFailure == nil,self.generation == submittedGeneration,submittedSequence>self.completedSequence else { return }
                    self.completedCursor = cursor; self.completedSequence = submittedSequence
                }
            }
        }
        if let drawable { command.present(drawable) }
        command.commit(); submitted = true
        if wait {
            command.waitUntilCompleted()
            if let error = command.error { throw error }
            if updatesCursor { completedCursor = cursor; completedSequence = submittedSequence }
        }
        if drawsGeometry {
            textureIndex = 1-textureIndex; needsClear = false
            if powerClock == nil { journey = nextJourney }
            frameCount += 1
        }
        return true
    }

    func makeSnapshotTarget(width: Int, height: Int) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = .renderTarget; d.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: d) else { throw AtlasError.unavailable("Snímek se nepodařilo připravit.") }
        return texture
    }

    static func snapshot(_ texture: MTLTexture) -> NSBitmapImageRep {
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: texture.width, pixelsHigh: texture.height,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: texture.width*4, bitsPerPixel: 32)!
        texture.getBytes(image.bitmapData!, bytesPerRow: texture.width*4,
                         from: MTLRegionMake2D(0,0,texture.width,texture.height), mipmapLevel: 0)
        // Metal output is BGRA, NSBitmapImageRep expects RGBA.
        let bytes = image.bitmapData!
        for i in stride(from: 0, to: texture.width*texture.height*4, by: 4) {
            let blue = bytes[i]; bytes[i] = bytes[i+2]; bytes[i+2] = blue
        }
        return image.retagging(with: .sRGB) ?? image
    }
}
