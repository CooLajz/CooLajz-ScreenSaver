import Foundation
import IOKit.ps

/// Power-source notifications, not a polling timer. Unknown readings preserve
/// the last known state; a fully charged Mac on its adapter is still on AC.
final class AtlasPowerMonitor {
    private var source: CFRunLoopSource?
    private(set) var onBattery = false
    var onChange: ((Bool) -> Void)?

    init() {
        refresh()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<AtlasPowerMonitor>.fromOpaque(context).takeUnretainedValue().refresh()
        },Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes) }
    }
    private func refresh() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return }
        let battery = type as String == kIOPSBatteryPowerValue
        guard battery != onBattery else { return }
        onBattery = battery; onChange?(battery)
    }
    deinit { if let source { CFRunLoopSourceInvalidate(source) } }
}

struct AtlasPowerFrame {
    var blend: Float
    var digits: SIMD4<UInt32>
    var glyphBlend: Float
    var position = SIMD2<Float>.zero
    var destination = SIMD2<Float>.zero
    var teleport: Float = -1
    var flutterPhase: Float = 0
}

/// The two short animation bursts use monotonic time. The displayed clock uses
/// wall time, so sleep, midnight, timezone changes and clock corrections work.
struct AtlasPersistentClock {
    static let morphDuration = 3.4
    static let digitDuration = 1.5
    static let teleportInterval = 300.0
    static let teleportDuration = 3.2
    private var position = SIMD2<Float>.zero
    private var destination = SIMD2<Float>.zero
    private var teleportStarted: Double?
    private var teleportDeadline = Double.infinity
    private var moveIndex: UInt64 = 0
    private let travelSeed: UInt64 = .random(in: 1...UInt64.max)
    private(set) var isEnabled = false
    private var from = 0.0, target = 0.0, changedAt = -Double.infinity
    private var digits: SIMD2<UInt32>?
    private var previous = SIMD2<UInt32>.zero
    private var digitChangedAt = -Double.infinity

    func blend(at time: Double) -> Double {
        let progress = min(1,max(0,(time-changedAt)/Self.morphDuration))
        return from+(target-from)*AtlasField.smooth(progress)
    }
    mutating func setEnabled(_ enabled: Bool,at time: Double) {
        guard enabled != isEnabled else { return }
        from = blend(at: time); target = enabled ? 1 : 0
        changedAt = time; isEnabled = enabled
        if enabled { teleportDeadline = time+Self.morphDuration+Self.teleportInterval }
    }
    mutating func changePosition(at time: Double) {
        guard isEnabled, teleportStarted == nil else { return }
        teleportDeadline = max(time,changedAt+Self.morphDuration)
    }
    func nextRefresh(after date: Date,at time: Double) -> Date {
        guard isEnabled else { return Self.nextMinute(after: date) }
        return min(Self.nextMinute(after: date),date.addingTimeInterval(max(0.01,teleportDeadline-time)))
    }
    func needsAnimation(at time: Double) -> Bool {
        (time-changedAt<Self.morphDuration && from != target)
            || (isEnabled && (time-digitChangedAt<Self.digitDuration || teleportStarted != nil || time>=teleportDeadline))
    }
    mutating func frame(at time: Double,date: Date) -> AtlasPowerFrame? {
        guard isEnabled || time-changedAt<Self.morphDuration else { return nil }
        if let started = teleportStarted, time-started>=Self.teleportDuration {
            position = destination; teleportStarted = nil
        }
        if isEnabled && blend(at: time)>=1 && time>=teleportDeadline && teleportStarted == nil {
            moveIndex &+= 1
            let h = AtlasField.hash(travelSeed &+ moveIndex)
            // Sample all four edges of the available placement area. The
            // renderer maps these normalized centers around the whole clock.
            let along = Float(h & 65535)/65535*2-1
            switch (h>>32)%4 {
            case 0: destination = SIMD2(-1,along)
            case 1: destination = SIMD2(1,along)
            case 2: destination = SIMD2(along,-1)
            default: destination = SIMD2(along,1)
            }
            let distance = destination-position
            if distance.x*distance.x+distance.y*distance.y<0.64 {
                destination = -position
            }
            teleportStarted = time; teleportDeadline = time+Self.teleportInterval
        }
        let next = AtlasClock.encode(date)
        if digits != next {
            previous = digits ?? next
            digitChangedAt = digits == nil ? -Double.infinity : time
            digits = next
        }
        return AtlasPowerFrame(blend: Float(blend(at: time)),
                               digits: SIMD4(previous.x,previous.y,next.x,next.y),
                               glyphBlend: Float(AtlasField.smooth(min(1,max(0,(time-digitChangedAt)/Self.digitDuration)))),
                               position: position,destination: destination,
                               teleport: teleportStarted.map { Float(min(1,max(0,(time-$0)/Self.teleportDuration))) } ?? -1)
    }
    /// Clip coordinates span [-aspect, aspect] by [-1, 1]. Keep the full
    /// HH:MM silhouette, filament displacement, teleport waves and halo inside
    /// a ten-percent screen inset. Clock size itself remains unchanged.
    static func screenOffset(for position: SIMD2<Float>,aspect: Float) -> SIMD2<Float> {
        let scale = min(0.92,0.46*aspect)*(1+0.10*sin(Float(-0.7)))
        let halfSize = SIMD2<Float>(1.56,0.52)*scale+SIMD2<Float>(repeating: 0.04)
        let available = SIMD2(max(0,0.8*aspect-halfSize.x),max(0,0.8-halfSize.y))
        // clockPoint's phase-zero vertical travel is below the screen center.
        return position*available+SIMD2(0,0.12*sin(Float(0.8)))
    }
    static func nextMinute(after date: Date) -> Date {
        Date(timeIntervalSince1970: (floor(date.timeIntervalSince1970/60)+1)*60)
    }
}
