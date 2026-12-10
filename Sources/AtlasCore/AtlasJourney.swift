/// Shared safety boundary, also used by native persistence and the WASM host.
/// 1e10 score units cover centuries at the normal tempo without Int overflow.
enum AtlasJourneyTime {
    static let maximum = 1e10
    static func isValid(_ time: Double) -> Bool { time.isFinite && time>=0 && time<=maximum }
    static func safe(_ time: Double) -> Double { isValid(time) ? time : 0 }
}

/// Portable animation state. Hosts provide elapsed frame time and local date
/// components, and own persistence and presentation.
struct AtlasJourney {
    private(set) var seed: UInt64
    private(set) var elapsed: Double
    private(set) var shapeElapsed: Double
    private var clock = AtlasClock()
    private var christmas = AtlasChristmas()
    private var pendingChristmas = false
    private var pendingClock = false

    init(seed: UInt64, elapsed: Double = 0, shapeElapsed: Double? = nil) {
        self.seed = seed
        self.elapsed = AtlasJourneyTime.safe(elapsed)
        self.shapeElapsed = AtlasJourneyTime.safe(shapeElapsed ?? elapsed)
    }

    mutating func showClockNow(settings: AtlasSettings) {
        guard settings.clock.enabled else { return }
        pendingChristmas = false
        pendingClock = true
        christmas.finish()
    }

    mutating func showChristmasNow() {
        pendingClock = false
        pendingChristmas = true
        clock.finish()
    }

    mutating func frame(delta: Double, width: Int, height: Int, backing: Double,
                        appearance: AtlasSettings, localTime: AtlasLocalTime,
                        referenceCircle: Bool = false,
                        clockPreview: (instant: AtlasLocalTime, showsDate: Bool, blend: Float)? = nil,
                        christmasPreview: (age: Double, blend: Float)? = nil) -> AtlasUniforms {
        let step = min(1.0/15, max(0, delta))
        let end = elapsed+step*appearance.speed
        // Integrate instead of multiplying the accumulated time by the
        // slider value: live changes cannot jump to a different profile.
        // A nominal profile interval is 24 units of this independent clock.
        let shapeEnd = shapeElapsed+step*24/appearance.shapeDuration
        let field = AtlasField(seed: seed)
        var uniforms = field.uniforms(time: end, delta: step, width: width, height: height, settings: appearance, shapeTime: shapeEnd)
        if referenceCircle {
            // Diagnostic comparison only: preserve the generated ornament,
            // fixing outline, outer rotation, scale and radial excursion.
            uniforms.sourceShape = SIMD4(0,5,1,0); uniforms.targetShape = uniforms.sourceShape
            uniforms.sourceFrame = SIMD4(1,1,0,0); uniforms.targetFrame = uniforms.sourceFrame
            uniforms.morph.x = 0; uniforms.orbit = .zero; uniforms.layout = SIMD4(0.93,0,0,0)
        }
        if !referenceCircle {
            if pendingChristmas && !clock.isPresenting {
                christmas.showNow(seed: seed)
                pendingChristmas = false
            }
            christmas.advance(step,seed: seed,enabled: appearance.holidaysEnabled && localTime.isChristmas,
                                  blocked: clock.isPresenting || pendingClock)
            if pendingClock && !christmas.isPresenting {
                clock.showNow(settings: appearance.clock); pendingClock = false
            }
            var clockSettings = appearance.clock
            clockSettings.enabled = clockSettings.enabled && !christmas.isPresenting && !pendingChristmas
            clock.advance(step,seed: seed,settings: clockSettings)
            clock.apply(to: &uniforms,localTime: localTime, preview: clockPreview)
            christmas.apply(to: &uniforms,seed: seed,preview: christmasPreview)
        }
        elapsed = end
        shapeElapsed = shapeEnd
        uniforms.style.x *= Float(backing)
        return uniforms
    }
}
