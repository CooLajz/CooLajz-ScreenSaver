import Foundation

extension AtlasSettings {
    static let defaults = UserDefaults(suiteName: "cz.coolajz.ScreenSaver.Atlas")!

    static func read(from store: UserDefaults = defaults) throws -> Self {
        guard let raw = store.object(forKey: "geometricAppearance") else { return Self() }
        guard let data = raw as? Data, let decoded = try? JSONDecoder().decode(Self.self,from: data) else {
            throw AtlasError.unavailable("Uložené nastavení nelze načíst. Původní data zůstala zachována; změny vzhledu se nebudou ukládat, dokud nebude problém vyřešen.")
        }
        return decoded.validated
    }
    static func load() -> Self {
        defaults.synchronize() // Configuration may have just changed in the saver host.
        do { return try read() }
        catch { AtlasPreferenceIssues.report(error); return Self() }
    }
    @discardableResult
    func save(to store: UserDefaults = Self.defaults) -> Bool {
        do {
            let previous = try Self.read(from: store) // Never overwrite unreadable data.
            if store.object(forKey: "geometricAppearance") != nil && previous == validated { return false }
            let data = try JSONEncoder().encode(validated)
            guard store.data(forKey: "geometricAppearance") != data else { return false }
            store.set(data,forKey: "geometricAppearance"); return true
        } catch { AtlasPreferenceIssues.report(error); return false }
    }
}

enum AtlasPreferenceIssues {
    static let notification = Notification.Name("AtlasPreferenceIssue")
    private static var reported = Set<String>()
    static func report(_ error: Error) {
        let message = error.localizedDescription
        DispatchQueue.main.async {
            guard reported.insert(message).inserted else { return }
            NSLog("Atlas: %@",message)
            NotificationCenter.default.post(name: notification,object: nil,userInfo: ["message":message])
        }
    }
}

/// The stored format is unchanged from 1.0.0; a missing shape clock means the
/// same time as the ornament. Invalid data is reported and left untouched.
struct AtlasJourneyCursor: Equatable {
    var seed: UInt64
    var elapsed: Double
    var shapeElapsed: Double

    static func load(from store: UserDefaults = AtlasSettings.defaults,prefix: String = "") throws -> Self {
        func time(_ key: String,_ fallback: Double) throws -> Double {
            guard let raw = store.object(forKey: prefix+key) else { return fallback }
            guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  AtlasJourneyTime.isValid(number.doubleValue) else {
                throw AtlasError.unavailable("Uložená pozice kresby má neplatný čas. Původní data zůstala zachována.")
            }
            return number.doubleValue
        }
        let rawSeed = store.object(forKey: prefix+AtlasField.journeySeedKey)
        let seed: UInt64
        if let rawSeed {
            guard let string = rawSeed as? String,let value = UInt64(string) else {
                throw AtlasError.unavailable("Uložená pozice kresby má neplatný identifikátor. Původní data zůstala zachována.")
            }
            seed = value
        } else { seed = .random(in: 1...UInt64.max) }
        let elapsed = try time(AtlasField.journeyTimeKey,0)
        return Self(seed: seed,elapsed: elapsed,shapeElapsed: try time(AtlasField.journeyShapeTimeKey,elapsed))
    }
    @discardableResult
    func save(to store: UserDefaults = AtlasSettings.defaults,prefix: String = "") -> Bool {
        do {
            guard AtlasJourneyTime.isValid(elapsed),AtlasJourneyTime.isValid(shapeElapsed) else {
                throw AtlasError.unavailable("Neplatnou pozici kresby nelze uložit.")
            }
            let previous = try Self.load(from: store,prefix: prefix)
            guard previous != self || store.object(forKey: prefix+AtlasField.journeySeedKey) == nil else { return false }
            store.set(String(seed),forKey: prefix+AtlasField.journeySeedKey)
            store.set(elapsed,forKey: prefix+AtlasField.journeyTimeKey)
            store.set(shapeElapsed,forKey: prefix+AtlasField.journeyShapeTimeKey)
            return true
        } catch { AtlasPreferenceIssues.report(error); return false }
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
