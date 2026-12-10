import AppKit
import MetalKit

final class AtlasView: MTKView, MTKViewDelegate {
    let renderer: AtlasRenderer
    private var renderFailed = false
    private var redrawScheduled = false
    private var lastTime: CFTimeInterval?
    private var envelope = AtlasPlaybackEnvelope()
    private var systemPaused = false
    private let powerMonitor: AtlasPowerMonitor
    private var persistentClock = AtlasPersistentClock()
    private var minuteTimer: Timer?
    private var clockObservers: [NSObjectProtocol] = []
    private var lastSteadyClockDigits: SIMD4<UInt32>?
    var externallyDriven = false { didSet { updatePlayback() } }
    var cadenceChanged: (() -> Void)?
    private var batteryPower = false
    var onBattery: Bool { batteryPower }
    var forceClock = false { didSet { reconcilePowerMode() } }
    var clockOnlyEnabled: Bool { persistentClock.isEnabled }
    private var flutterPhase = 0.0
    private var selectedMode: AtlasPowerMode { batteryPower ? renderer.settings.batteryMode : renderer.settings.adapterMode }
    private var activeMode: AtlasPowerMode { forceClock ? .clock : selectedMode }
    private var animatedClock: Bool { !batteryPower && selectedMode == .clock }
    private var nominalInterval: Double { 1/Double(activeMode.framesPerSecond) }

    private func reconcilePowerMode() {
        persistentClock.setEnabled(activeMode == .clock,at: CACurrentMediaTime())
        let fps = activeMode.framesPerSecond
        if preferredFramesPerSecond != fps { preferredFramesPerSecond = fps }
        lastSteadyClockDigits = nil; lastTime = nil
        updatePlayback()
    }

    func applySettings(_ settings: AtlasSettings) {
        let previousMode = activeMode
        let wasAnimated = animatedClock
        renderer.settings = settings
        if previousMode != activeMode || wasAnimated != animatedClock {
            reconcilePowerMode()
        } else if isPaused {
            redrawAppearance()
        }
    }
    func changeClockPosition() {
        guard clockOnlyEnabled else { return }
        persistentClock.changePosition(at: CACurrentMediaTime())
        lastSteadyClockDigits = nil
        updatePlayback()
    }
    var pauseTransitionDuration = 0.0
    var animationPaused = false {
        didSet { if oldValue != animationPaused { updatePlayback() } }
    }
    var failureHandler: ((Error) -> Void)?

    init(frame: NSRect, renderer: AtlasRenderer, powerMonitor: AtlasPowerMonitor = AtlasPowerMonitor()) {
        self.renderer = renderer; self.powerMonitor = powerMonitor
        super.init(frame: frame, device: renderer.device)
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        clearColor = MTLClearColorMake(0,0,0,1)
        preferredFramesPerSecond = 30
        enableSetNeedsDisplay = false
        delegate = self
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        (layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        renderer.failureHandler = { [weak self] error in self?.handleFailure(error) }
        powerMonitor.onChange = { [weak self] in self?.setBatteryPower($0) }
        setBatteryPower(powerMonitor.onBattery)
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            clockObservers.append(NotificationCenter.default.addObserver(forName: name,object: nil,queue: .main) { [weak self] _ in
                guard let self else { return }
                self.renderer.invalidateLocalTime()
                if self.isPaused { self.redrawAppearance() }
            })
        }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) není podporováno") }
    func resetTiming() { lastTime = nil }
    func setPlaybackSuspended(_ paused: Bool,immediate: Bool = false) {
        systemPaused = paused; updatePlayback(immediate: immediate)
    }
    func setBatteryPower(_ battery: Bool) {
        batteryPower = battery
        reconcilePowerMode()
    }
    func redrawAppearance() {
        lastSteadyClockDigits = nil
        if !systemPaused { draw() }
    }
    func renderSnapshot(target: MTLTexture) throws {
        var clock = persistentClock.frame(at: CACurrentMediaTime(),date: Date())
        clock?.flutterPhase = Float(flutterPhase)
        try renderer.render(target: target,delta: 0,wait: true,powerClock: clock)
    }
    var nextFrameInterval: Double {
        if renderFailed { return 60 }
        if persistentClock.isEnabled && !animatedClock && !persistentClock.needsAnimation(at: CACurrentMediaTime()) {
            return max(0.01,persistentClock.nextRefresh(after: Date(),at: CACurrentMediaTime()).timeIntervalSinceNow)
        }
        return nominalInterval
    }
    private func updatePlayback(immediate: Bool = false) {
        let paused = animationPaused || systemPaused
        let duration = immediate ? 0 : pauseTransitionDuration
        let wasStopped = isPaused
        envelope.setPaused(paused,duration: duration,at: CACurrentMediaTime())
        if duration<=0 || (!paused && wasStopped) { lastTime = nil }
        settlePlayback(at: CACurrentMediaTime())
        if wasStopped && !systemPaused { redrawAppearance() }
    }
    private func settlePlayback(at now: Double) {
        minuteTimer?.invalidate(); minuteTimer = nil
        if renderFailed { isPaused = true; cadenceChanged?(); return }
        let stopped = (animationPaused || systemPaused) && envelope.rate(at: now) == 0
        let clockIdle = persistentClock.isEnabled && !animatedClock && !persistentClock.needsAnimation(at: now)
        isPaused = externallyDriven || stopped || clockIdle
        if clockIdle && !animationPaused && !systemPaused && !externallyDriven {
            let timer = Timer(fire: persistentClock.nextRefresh(after: Date(),at: now),interval: 0,repeats: false) { [weak self] _ in
                guard let self else { return }
                self.draw() // Detect new digits and start only their short morph.
            }
            timer.tolerance = 0.1
            minuteTimer = timer; RunLoop.main.add(timer,forMode: .common)
        }
        cadenceChanged?()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); displayConfigurationDidChange()
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties(); displayConfigurationDidChange()
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { displayConfigurationDidChange() }
    func displayConfigurationDidChange() {
        // MetalKit adapts its display link and drawable to the new screen.
        // Keep the selected frame-rate preference and discard the monitor-switch gap.
        lastTime = nil; lastSteadyClockDigits = nil
        guard isPaused, !redrawScheduled else { return }
        redrawScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.redrawScheduled = false
            self.redrawAppearance()
        }
    }

    private func handleFailure(_ error: Error) {
        guard !renderFailed else { return }
        renderFailed = true
        minuteTimer?.invalidate(); minuteTimer = nil
        isPaused = true; cadenceChanged?()
        failureHandler?(error)
        NSLog("Atlas: %@",error.localizedDescription)
    }

    func draw(in view: MTKView) {
        guard !renderFailed else { return }
        let now = CACurrentMediaTime()
        guard !systemPaused || envelope.rate(at: now)>0 else { return }
        var power = persistentClock.frame(at: now,date: Date())
        let steady = power?.blend == 1 && !animatedClock && !persistentClock.needsAnimation(at: now)
        if steady && lastSteadyClockDigits == power?.digits { settlePlayback(at: now); return }
        guard let drawable = currentDrawable else {
            // Retry the first frame after reparenting/wake, rather than holding
            // a stale clock for another minute when no drawable is ready yet.
            isPaused = externallyDriven || animationPaused || systemPaused
            return
        }
        let elapsed = min(1.0/15,max(0,lastTime.map { now - $0 } ?? nominalInterval))
        let delta = envelope.animationTime(from: now-elapsed,to: now)
        var nextPhase = flutterPhase
        if animatedClock && power != nil {
            nextPhase = (flutterPhase+delta*0.39).truncatingRemainder(dividingBy: 2 * .pi)
        }
        power?.flutterPhase = Float(nextPhase)
        do {
            if try renderer.render(target: drawable.texture, delta: delta,
                                   backing: Double(window?.backingScaleFactor ?? 1), drawable: drawable,
                                   powerClock: power,powerFrameInterval: elapsed) {
                flutterPhase = nextPhase
                lastTime = now
                lastSteadyClockDigits = steady ? power?.digits : nil
                settlePlayback(at: now)
            }
        } catch {
            renderer.recordGPUFailure(error)
            handleFailure(error)
        }
    }
    deinit {
        minuteTimer?.invalidate()
        for observer in clockObservers { NotificationCenter.default.removeObserver(observer) }
    }
}
