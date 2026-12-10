struct AtlasClockSettings: Codable, Equatable {
    static let delayRange = 30.0...1800.0
    static let durationRange = 8.0...90.0

    var earliest = 300.0
    var latest = 440.0
    var duration = 15.0
    var enabled = true

    var validated: Self {
        func bounded(_ value: Double,_ range: ClosedRange<Double>,_ fallback: Double) -> Double {
            value.isFinite ? min(range.upperBound,max(range.lowerBound,value)) : fallback
        }
        let first = bounded(earliest,Self.delayRange,300)
        return Self(earliest: first,latest: max(first,bounded(latest,Self.delayRange,440)),
                    duration: bounded(duration,Self.durationRange,15),enabled: enabled)
    }
}

enum AtlasPowerMode: String, Codable, CaseIterable {
    case high, reduced, clock

    var framesPerSecond: Int { self == .high ? 60 : 30 }
}

struct AtlasSettings: Codable, Equatable {
    static let defaultSpeed = 6.0
    // Keep stored/rendered speed in the original clock units so existing
    // journeys retain their tempo. The control uses a smooth 1...10 scale.
    static let speedRange = 6.0...24.0
    static let speedControlRange = 1.0...10.0

    static func speed(forControl value: Double) -> Double {
        let x = value.isFinite ? min(10, max(1, value)) : 1
        return 0.1*x*x + 0.9*x + 5
    }

    var speedControlValue: Double {
        let value = speed.isFinite ? min(24, max(6, speed)) : Self.defaultSpeed
        return (-0.9 + (0.81 + 0.4*(value-5)).squareRoot())/0.2
    }
    static let defaultShapeDuration = 8.0
    static let shapeDurationRange = 3.0...40.0

    var speed: Double = AtlasSettings.defaultSpeed
    var shapeDuration: Double = AtlasSettings.defaultShapeDuration
    var trail: Double = 0.55
    var density: Int = 96
    var lineWidth: Double = 0.6
    var glow: Double = 0.55
    var luminosity: Double = 1.35
    var clock = AtlasClockSettings()
    var holidaysEnabled = false
    var batteryMode: AtlasPowerMode = .clock
    var adapterMode: AtlasPowerMode = .reduced

    var validated: Self {
        var result = self
        result.clock = clock.validated
        result.speed = speed.isFinite ? min(Self.speedRange.upperBound, max(Self.speedRange.lowerBound, speed)) : Self.defaultSpeed
        result.shapeDuration = shapeDuration.isFinite ? min(Self.shapeDurationRange.upperBound, max(Self.shapeDurationRange.lowerBound, shapeDuration)) : Self.defaultShapeDuration
        result.trail = trail.isFinite ? min(3, max(0.15, trail)) : 0.55
        result.density = min(288, max(48, density)) / 4 * 4
        result.lineWidth = lineWidth.isFinite ? min(1.2, max(0.4, lineWidth)) : 0.7
        result.glow = glow.isFinite ? min(1, max(0, glow)) : 0.55
        result.luminosity = luminosity.isFinite ? min(2.5, max(0.35, luminosity)) : 1.35
        return result
    }


}

extension AtlasSettings {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        speed = try values.decodeIfPresent(Double.self,forKey: .speed) ?? Self.defaultSpeed
        shapeDuration = try values.decodeIfPresent(Double.self,forKey: .shapeDuration) ?? Self.defaultShapeDuration
        trail = try values.decodeIfPresent(Double.self,forKey: .trail) ?? 0.55
        density = try values.decodeIfPresent(Int.self,forKey: .density) ?? 96
        lineWidth = try values.decodeIfPresent(Double.self,forKey: .lineWidth) ?? 0.6
        clock = try values.decodeIfPresent(AtlasClockSettings.self,forKey: .clock) ?? AtlasClockSettings()
        holidaysEnabled = try values.decodeIfPresent(Bool.self,forKey: .holidaysEnabled) ?? false
        batteryMode = try values.decodeIfPresent(AtlasPowerMode.self,forKey: .batteryMode) ?? .clock
        adapterMode = try values.decodeIfPresent(AtlasPowerMode.self,forKey: .adapterMode) ?? .reduced
        luminosity = try values.decodeIfPresent(Double.self,forKey: .luminosity) ?? 1.35
        glow = try values.decodeIfPresent(Double.self,forKey: .glow) ?? 0.55
    }
}
