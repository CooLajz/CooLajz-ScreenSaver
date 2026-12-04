struct AtlasLocalTime {
    var minuteID: Int64
    var year: Int
    var month: Int
    var day: Int
    var hour: Int
    var minute: Int

    var isChristmas: Bool { month == 12 && (1...30).contains(day) }
}

/// Independent of the ornament speed and shape duration. Time only advances
/// while frames are displayed, so the next appearance cannot expire in sleep.
struct AtlasClock {
    private(set) var elapsed = 0.0
    private struct Appearance {
        let start: Double
        let duration: Double
        let date: Bool
        var end: Double { start+duration }
    }
    private var active: Appearance?
    private var exit: (start: Double, blend: Float)?
    private static let exitDuration = 1.6
    private var cycle = 0
    private var waitingSince = 0.0
    private var plannedSettings: AtlasClockSettings?
    private var deadline = 0.0
    private var minute: Int64?
    private var digits = SIMD2<UInt32>.zero
    private var previous = SIMD2<UInt32>.zero
    private var changedAt = 0.0

    var isPresenting: Bool { active != nil }

    mutating func finish() {
        guard active != nil, exit == nil else { return }
        exit = (elapsed,presentation().blend)
    }

    func presentation() -> (blend: Float, date: Bool) {
        guard let active else { return (0,false) }
        if let exit {
            let progress = min(1,(elapsed-exit.start)/Self.exitDuration)
            return (exit.blend*Float(1-AtlasField.smooth(progress)),active.date)
        }
        let age = elapsed-active.start, remaining = active.end-elapsed
        let ramp = min(3.4,active.duration*0.25)
        return (Float(AtlasField.smooth(max(0,min(1,age/ramp,remaining/ramp)))),active.date)
    }

    private mutating func endAppearanceIfNeeded() {
        guard let active else { return }
        let end = exit.map { $0.start+Self.exitDuration } ?? active.end
        guard elapsed >= end else { return }
        self.active = nil
        exit = nil
        waitingSince = end
        plannedSettings = nil
        cycle += 1
    }

    mutating func advance(_ delta: Double,seed: UInt64,settings: AtlasClockSettings) {
        if !settings.enabled, exit == nil, let active, elapsed < active.end {
            let blend = presentation().blend
            if blend > 0 { exit = (elapsed,blend) }
            else { self.active = nil; plannedSettings = nil }
        }
        elapsed += delta
        endAppearanceIfNeeded()
        if !settings.enabled {
            if active == nil { waitingSince = elapsed; plannedSettings = nil }
            return
        }
        guard active == nil else { return }
        let field = AtlasField(seed: seed)
        if plannedSettings != settings {
            deadline = waitingSince+settings.earliest+(settings.latest-settings.earliest)*field.unit(cycle,0x13a1)
            plannedSettings = settings
        }
        if elapsed >= deadline {
            active = Appearance(start: elapsed,duration: settings.duration,date: field.unit(cycle,0x13a2)<0.44)
        }
    }

    mutating func showNow(settings: AtlasClockSettings) {
        guard settings.enabled, active == nil else { return }
        active = Appearance(start: elapsed,duration: settings.duration,date: true)
    }

    static func encode(_ time: AtlasLocalTime) -> SIMD2<UInt32> {
        func pack(_ value: Int,count: Int) -> UInt32 {
            var n = max(0,value), result: UInt32 = 0
            for i in 0..<count {
                result |= UInt32(n%10) << (4*i)
                n /= 10
            }
            return result
        }
        return SIMD2(pack(time.hour*100+time.minute,count: 4),
                     pack(time.day*1_000_000+time.month*10_000+time.year%10_000,count: 8))
    }

    mutating func apply(to u: inout AtlasUniforms,
                        localTime: AtlasLocalTime, preview: (instant: AtlasLocalTime, showsDate: Bool, blend: Float)?) {
        let moment = presentation()
        let blend = preview?.blend ?? moment.blend
        guard blend > 0 else { minute = nil; return }
        let now = preview?.instant ?? localTime
        let currentMinute = now.minuteID
        if minute != currentMinute {
            let next = Self.encode(now)
            previous = minute == nil ? next : digits
            digits = next; minute = currentMinute; changedAt = elapsed
        }
        let phase = (elapsed*0.39).truncatingRemainder(dividingBy: 2 * .pi)
        let glyphBlend = AtlasField.smooth(min(1,(elapsed-changedAt)/0.55))
        u.clock = SIMD4(blend,(preview?.showsDate ?? moment.date) ? 1 : 0,Float(glyphBlend),Float(phase))
        u.clockDigits = SIMD4(previous.x,previous.y,digits.x,digits.y)
    }
}

/// Small scene scheduler; particle positions and all curves remain on Metal.
/// Waiting counts visible playback, independently of the user's speed setting.
struct AtlasChristmas {
    static let delay = 720.0...1080.0
    static let hold = 120.0...150.0
    static let ramp = 5.0
    static let snowCount = 90
    static let candleCount = 14
    static let fillCount = 4
    static let starSegments = 50
    static let decorationCount = starSegments+candleCount*32+snowCount*18
    private(set) var elapsed = 0.0
    private var cycle = 0
    private var waitStarted = 0.0
    private var enabled = false
    private var active: (start: Double, duration: Double, variant: Int)?
    private var exit: (start: Double, blend: Float, lights: Float)?
    var isPresenting: Bool { active != nil }

    var blend: Float {
        guard let active else { return 0 }
        if let exit {
            return exit.blend*Float(1-AtlasField.smooth(min(1,max(0,(elapsed-exit.start-1.2)/2.5))))
        }
        let f = min(1,max(0,min(elapsed-active.start,active.start+active.duration-elapsed)/Self.ramp))
        return Float(AtlasField.smooth(f))
    }

    private var lights: Float {
        guard let active else { return 0 }
        if let exit {
            let f = min(1,max(0,(elapsed-exit.start)/1.2))
            return exit.lights*Float(1-AtlasField.smooth(f))
        }
        return Self.lightEnvelope(age: elapsed-active.start,duration: active.duration)
    }

    static func lightEnvelope(age: Double,duration: Double) -> Float {
        let f = max(0,min(1,(age-ramp)/2.5,(duration-ramp-age)/2.5))
        return Float(AtlasField.smooth(f))
    }

    mutating func finish() {
        guard active != nil, exit == nil else { return }
        exit = (elapsed,blend,lights)
    }

    mutating func advance(_ delta: Double,seed: UInt64,enabled: Bool,blocked: Bool) {
        if self.enabled && !enabled { finish() }
        self.enabled = enabled
        elapsed += delta
        if let active {
            let end = exit.map { $0.start+3.7 } ?? (active.start+active.duration)
            if elapsed >= end {
                self.active = nil; exit = nil; waitStarted = elapsed; cycle += 1
            }
            return
        }
        guard enabled else { waitStarted = elapsed; return }
        let field = AtlasField(seed: seed)
        let wait = Self.delay.lowerBound+(Self.delay.upperBound-Self.delay.lowerBound)*field.unit(cycle,0xf001)
        if !blocked && elapsed-waitStarted >= wait { showNow(seed: seed) }
    }

    /// Manual previews are also allowed with automatic Christmas visits off.
    mutating func showNow(seed: UInt64) {
        guard active == nil else { return }
        let duration = Self.hold.lowerBound+(Self.hold.upperBound-Self.hold.lowerBound)*AtlasField(seed: seed).unit(cycle,0xf002)
        active = (elapsed,duration+2*Self.ramp,cycle)
    }

    static func fillStyle(seed: UInt64,variant: Int) -> Int {
        min(fillCount-1,Int(AtlasField(seed: seed).unit(variant,0xf007)*Double(fillCount)))
    }

    static func frame(seed: UInt64,variant: Int,aspect: Double) -> SIMD4<Float> {
        let field = AtlasField(seed: seed)
        let scale = min(1.0,aspect*1.15)*(0.78+0.18*field.unit(variant,0xf003))
        let margin = max(0,aspect-0.64*scale-0.12)
        let x = (field.unit(variant,0xf004)*2-1)*margin
        let top = -1+1.22*scale, bottom = 1-0.82*scale
        let y = top+(bottom-top)*field.unit(variant,0xf005)
        return SIMD4(Float(x),Float(y),Float(scale),Float(fillStyle(seed: seed,variant: variant)))
    }

    func apply(to u: inout AtlasUniforms,seed: UInt64,preview: (age: Double,blend: Float)?) {
        guard let active = active ?? preview.map({ _ in (start: elapsed,duration: 140.0,variant: 0) }) else { return }
        let age = preview?.age ?? (elapsed-active.start)
        u.christmas = SIMD4(preview?.blend ?? blend,Float(age),Float(AtlasField(seed: seed).unit(active.variant,0xf006)*1000),
                           preview == nil ? lights : Self.lightEnvelope(age: age,duration: active.duration))
        u.treeFrame = Self.frame(seed: seed,variant: active.variant,aspect: Double(u.viewport.z))
    }
}
