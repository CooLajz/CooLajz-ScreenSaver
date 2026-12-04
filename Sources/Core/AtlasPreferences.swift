import Foundation

extension AtlasSettings {
    static let defaults = UserDefaults(suiteName: "cz.coolajz.ScreenSaver.Atlas")!

    static func load() -> Self {
        defaults.synchronize()
        guard let data = defaults.data(forKey: "geometricAppearance"),
              let decoded = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return decoded.validated
    }

    func save() {
        if let data = try? JSONEncoder().encode(validated) { Self.defaults.set(data, forKey: "geometricAppearance") }
    }
}

extension AtlasField {
    static let journeySeedKey = "morphJourneySeed.v1"
    static let journeyTimeKey = "morphJourneyTime.v1"
    static let journeyShapeTimeKey = "morphJourneyShapeTime.v1"
}

extension AtlasLocalTime {
    init(date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) {
        let c = calendar.dateComponents([.hour,.minute,.day,.month,.year], from: date)
        self.init(minuteID: Int64(floor(date.timeIntervalSince1970/60)),
                  year: c.year ?? 2000, month: c.month ?? 1, day: c.day ?? 1,
                  hour: c.hour ?? 0, minute: c.minute ?? 0)
    }
}

extension AtlasClock {
    static func encode(_ date: Date, timeZone: TimeZone = .current) -> SIMD2<UInt32> {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return encode(AtlasLocalTime(date: date, calendar: calendar))
    }
}

enum AtlasHolidays {
    static func isChristmas(on date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Bool {
        AtlasLocalTime(date: date, calendar: calendar).isChristmas
    }
}

struct AtlasPauseState {
    var asleep = false, inactive = false, locked = false, saver = false
    var fullscreen = false, hidden = false, manual = false
    var urgent: Bool { asleep || inactive || locked || saver }
    var systemPaused: Bool { urgent || fullscreen || hidden }
    var paused: Bool { systemPaused || manual }
    var reason: String {
        if asleep { return "Displej spí" }
        if inactive { return "Neaktivní relace" }
        if locked { return "Mac je zamčený" }
        if saver { return "Běží systémový spořič" }
        if manual { return "Pozastaveno" }
        if fullscreen { return "Aplikace přes celou obrazovku" }
        if hidden { return "Náhled není viditelný" }
        return "Živé pozadí"
    }
}
