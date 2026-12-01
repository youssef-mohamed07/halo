import AppKit
import Foundation

/// What the Today tab shows for daily prayer. Nothing is assumed: the user picks.
enum Faith: String, CaseIterable, Identifiable {
    case none, islam, christianity

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .islam: return "Islam · Prayer times"
        case .christianity: return "Christianity · Agpeya"
        }
    }
}

enum PrayerMethod: String, CaseIterable, Identifiable {
    case egypt, mwl, ummAlQura, isna, karachi, dubai, kuwait, qatar, singapore, turkey, france, tehran

    var id: String { rawValue }

    var label: String {
        switch self {
        case .egypt: return "Egyptian Authority"
        case .mwl: return "Muslim World League"
        case .ummAlQura: return "Umm al-Qura (Makkah)"
        case .isna: return "ISNA (North America)"
        case .karachi: return "Karachi"
        case .dubai: return "Dubai"
        case .kuwait: return "Kuwait"
        case .qatar: return "Qatar"
        case .singapore: return "Singapore · Malaysia · Indonesia"
        case .turkey: return "Diyanet (Turkey)"
        case .france: return "UOIF (France)"
        case .tehran: return "Tehran"
        }
    }

    var fajrAngle: Double {
        switch self {
        case .egypt: return 19.5
        case .mwl, .karachi, .kuwait, .qatar, .turkey: return 18
        case .ummAlQura: return 18.5
        case .isna: return 15
        case .dubai: return 18.2
        case .singapore: return 20
        case .france: return 12
        case .tehran: return 17.7
        }
    }

    /// Isha by angle, or a fixed number of minutes after Maghrib.
    var isha: (angle: Double?, minutes: Double?) {
        switch self {
        case .egypt: return (17.5, nil)
        case .mwl, .turkey: return (17, nil)
        case .ummAlQura, .qatar: return (nil, 90)
        case .isna: return (15, nil)
        case .karachi: return (18, nil)
        case .dubai: return (18.2, nil)
        case .kuwait: return (17.5, nil)
        case .singapore: return (18, nil)
        case .france: return (12, nil)
        case .tehran: return (14, nil)
        }
    }

    /// Maghrib by sun angle (Tehran) instead of sunset.
    var maghribAngle: Double? { self == .tehran ? 4.5 : nil }

    /// The method mosques use in a country (ISO code), Muslim World League elsewhere.
    static func recommended(forCountry code: String?) -> PrayerMethod {
        switch code?.uppercased() {
        case "EG", "SD", "LY", "SY", "LB", "IQ", "PS", "JO": return .egypt
        case "SA", "YE", "BH", "OM": return .ummAlQura
        case "AE": return .dubai
        case "KW": return .kuwait
        case "QA": return .qatar
        case "US", "CA": return .isna
        case "PK", "IN", "BD", "AF": return .karachi
        case "MY", "SG", "ID", "BN": return .singapore
        case "TR": return .turkey
        case "FR": return .france
        case "IR": return .tehran
        default: return .mwl
        }
    }
}

struct Prayer: Identifiable, Equatable {
    enum Tradition { case islam, christianity, sun }

    let name: String
    let arabic: String
    let time: Date
    let isPrayer: Bool
    var tradition: Tradition = .islam
    var id: String { name + "\(time.timeIntervalSince1970)" }
}

/// Astronomical prayer times (the PrayTimes.org method, as used by Aladhan and most apps),
/// computed on the Mac, no network. Checked against Egypt's published Cairo times (within a minute).
enum PrayerCalculator {
    /// Minutes added to each prayer, by name ("Fajr": 2), to match a local mosque.
    typealias Offsets = [String: Int]

    static func times(for date: Date, lat: Double, lon: Double, method: PrayerMethod, hanafi: Bool,
                      offsets: Offsets = [:]) -> [Prayer] {
        // The local calendar day, always Gregorian (a Mac set to the Hijri calendar would otherwise
        // give year 1448 to the astronomy).
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .current
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let m = c.month, let d = c.day else { return [] }
        let jd = julian(y, m, d) - lon / (15 * 24)

        func sun(_ t: Double) -> (decl: Double, eqt: Double) {
            let days = jd + t - 2451545.0
            let g = fixAngle(357.529 + 0.98560028 * days)
            let q = fixAngle(280.459 + 0.98564736 * days)
            let l = fixAngle(q + 1.915 * dsin(g) + 0.020 * dsin(2 * g))
            let e = 23.439 - 0.00000036 * days
            let ra = fixHour(datan2(dcos(e) * dsin(l), dcos(l)) / 15)
            return (dasin(dsin(e) * dsin(l)), q / 15 - ra)
        }
        func midDay(_ t: Double) -> Double { fixHour(12 - sun(t).eqt) }
        /// nil when the sun never gets that low (summer nights far north).
        func angleTime(_ angle: Double, _ t: Double, before: Bool) -> Double? {
            let decl = sun(t).decl
            let x = (-dsin(angle) - dsin(decl) * dsin(lat)) / (dcos(decl) * dcos(lat))
            guard x >= -1, x <= 1 else { return nil }
            let h = dacos(x) / 15
            return midDay(t) + (before ? -h : h)
        }
        func asrTime(_ factor: Double, _ t: Double) -> Double? {
            let decl = sun(t).decl
            return angleTime(-dacot(factor + dtan(abs(lat - decl))), t, before: false)
        }

        let dhuhr = midDay(12 / 24)
        guard let sunrise = angleTime(0.833, 6 / 24, before: true),
              let sunset = angleTime(0.833, 18 / 24, before: false) else { return [] } // polar day or night
        let asr = asrTime(hanafi ? 2 : 1, 13 / 24) ?? (dhuhr + sunset) / 2
        let maghrib = method.maghribAngle.flatMap { angleTime($0, 18 / 24, before: false) } ?? sunset

        // Far from the equator the sun may not reach Fajr/Isha depth (or only very late):
        // then no more than a part of the night, by the angle (the "angle-based" rule).
        let night = 24 - (sunset - sunrise)
        var fajr = angleTime(method.fajrAngle, 5 / 24, before: true) ?? .nan
        let fajrLimit = method.fajrAngle / 60 * night
        if fajr.isNaN || sunrise - fajr > fajrLimit { fajr = sunrise - fajrLimit }
        var isha: Double
        if let minutes = method.isha.minutes {
            isha = maghrib + minutes / 60
        } else {
            let angle = method.isha.angle ?? 17
            isha = angleTime(angle, 18 / 24, before: false) ?? .nan
            let ishaLimit = angle / 60 * night
            if isha.isNaN || isha - sunset > ishaLimit { isha = sunset + ishaLimit }
        }

        // Hours of the day in UTC from the local date's midnight UTC: no time zone or DST arithmetic.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let midnightUTC = utc.date(from: DateComponents(year: y, month: m, day: d)) else { return [] }
        func at(_ hours: Double, _ name: String) -> Date {
            let seconds = (hours - lon / 15) * 3600 + Double(offsets[name] ?? 0) * 60
            let exact = midnightUTC.addingTimeInterval(seconds)
            return Date(timeIntervalSince1970: (exact.timeIntervalSince1970 / 60).rounded() * 60)
        }
        return [
            Prayer(name: "Fajr", arabic: "الفجر", time: at(fajr, "Fajr"), isPrayer: true),
            Prayer(name: "Sunrise", arabic: "الشروق", time: at(sunrise, "Sunrise"), isPrayer: false),
            Prayer(name: "Dhuhr", arabic: "الظهر", time: at(dhuhr, "Dhuhr"), isPrayer: true),
            Prayer(name: "Asr", arabic: "العصر", time: at(asr, "Asr"), isPrayer: true),
            Prayer(name: "Maghrib", arabic: "المغرب", time: at(maghrib, "Maghrib"), isPrayer: true),
            Prayer(name: "Isha", arabic: "العشاء", time: at(isha, "Isha"), isPrayer: true),
        ]
    }

    /// Coptic Agpeya hours. Prime follows sunrise and Vespers follows sunset when the location is known;
    /// otherwise the traditional 6 AM / 6 PM.
    static func agpeya(for date: Date, lat: Double?, lon: Double?) -> [Prayer] {
        let start = Calendar.current.startOfDay(for: date)
        func at(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3600) }
        var sunrise = at(6), sunset = at(18)
        if let lat, let lon {
            let sun = times(for: date, lat: lat, lon: lon, method: .egypt, hanafi: false)
            if sun.count == 6 {
                sunrise = sun[1].time
                sunset = sun[4].time
            }
        }
        let hours: [(String, String, Date)] = [
            ("Prime", "باكر", sunrise),
            ("Terce", "الساعة الثالثة", at(9)),
            ("Sext", "الساعة السادسة", at(12)),
            ("None", "الساعة التاسعة", at(15)),
            ("Vespers", "الغروب", sunset),
            ("Compline", "النوم", at(21)),
            ("Midnight", "نصف الليل", at(24)),
        ]
        return hours.map { Prayer(name: $0.0, arabic: $0.1, time: $0.2, isPrayer: true, tradition: .christianity) }
    }

    /// Sunrise and sunset only, for people who chose no prayer times.
    static func sun(for date: Date, lat: Double, lon: Double) -> [Prayer] {
        let all = times(for: date, lat: lat, lon: lon, method: .egypt, hanafi: false)
        guard all.count == 6 else { return [] }
        return [
            Prayer(name: "Sunrise", arabic: "الشروق", time: all[1].time, isPrayer: false, tradition: .sun),
            Prayer(name: "Sunset", arabic: "الغروب", time: all[4].time, isPrayer: false, tradition: .sun),
        ]
    }

    private static func julian(_ year: Int, _ month: Int, _ day: Int) -> Double {
        var y = Double(year), m = Double(month)
        if m <= 2 { y -= 1; m += 12 }
        let a = floor(y / 100)
        let b = 2 - a + floor(a / 4)
        return floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + Double(day) + b - 1524.5
    }

    private static func dsin(_ d: Double) -> Double { sin(d * .pi / 180) }
    private static func dcos(_ d: Double) -> Double { cos(d * .pi / 180) }
    private static func dtan(_ d: Double) -> Double { tan(d * .pi / 180) }
    private static func dasin(_ x: Double) -> Double { asin(x) * 180 / .pi }
    private static func dacos(_ x: Double) -> Double { acos(x) * 180 / .pi }
    private static func datan2(_ y: Double, _ x: Double) -> Double { atan2(y, x) * 180 / .pi }
    private static func dacot(_ x: Double) -> Double { atan(1 / x) * 180 / .pi }
    private static func fixAngle(_ a: Double) -> Double { a - 360 * floor(a / 360) }
    private static func fixHour(_ a: Double) -> Double { a - 24 * floor(a / 24) }
}

@MainActor
final class PrayerStore: ObservableObject {
    static let adjustable = ["Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha"]

    @Published private(set) var today: [Prayer] = []
    @Published private(set) var tomorrowFajr: Prayer?
    @Published private(set) var hasLocation = false
    @Published private(set) var placeName: String?
    /// The method by country (true by default) or the one picked in the menu.
    @Published var automaticMethod: Bool {
        didSet { UserDefaults.standard.set(automaticMethod, forKey: "halo.prayer.auto"); recompute() }
    }
    @Published var method: PrayerMethod {
        didSet { UserDefaults.standard.set(method.rawValue, forKey: "halo.prayer.method"); recompute() }
    }
    @Published var hanafi: Bool {
        didSet { UserDefaults.standard.set(hanafi, forKey: "halo.prayer.hanafi"); recompute() }
    }
    /// Minutes added per prayer, to match the local mosque.
    @Published var offsets: PrayerCalculator.Offsets {
        didSet { UserDefaults.standard.set(offsets, forKey: "halo.prayer.offsets"); recompute() }
    }
    @Published var alertsEnabled: Bool {
        didSet { UserDefaults.standard.set(alertsEnabled, forKey: "halo.prayer.alerts") }
    }
    @Published var faith: Faith {
        didSet { UserDefaults.standard.set(faith.rawValue, forKey: "halo.faith"); recompute() }
    }
    /// False until the user picks a faith (or None) on the Today tab.
    @Published private(set) var faithChosen: Bool
    /// Christian verse of the day in Arabic (Van Dyke) or English (KJV).
    @Published var verseInArabic: Bool {
        didSet { UserDefaults.standard.set(verseInArabic, forKey: "halo.verse.arabic") }
    }
    /// Days added to the Umm al-Qura Hijri date, where the month starts by local sighting.
    @Published var hijriOffset: Int {
        didSet { UserDefaults.standard.set(hijriOffset, forKey: FaithCalendar.hijriOffsetKey) }
    }

    var onPrayerTime: ((Prayer) -> Void)?

    private var location: (lat: Double, lon: Double)?
    private var country: String?
    private var lastCheck = Date()
    private var timer: Timer?

    init() {
        let d = UserDefaults.standard
        method = PrayerMethod(rawValue: d.string(forKey: "halo.prayer.method") ?? "") ?? .egypt
        automaticMethod = d.object(forKey: "halo.prayer.auto") as? Bool ?? true
        hanafi = d.bool(forKey: "halo.prayer.hanafi")
        offsets = d.dictionary(forKey: "halo.prayer.offsets") as? PrayerCalculator.Offsets ?? [:]
        alertsEnabled = d.object(forKey: "halo.prayer.alerts") as? Bool ?? true
        faith = Faith(rawValue: d.string(forKey: "halo.faith") ?? "") ?? .none
        faithChosen = d.bool(forKey: "halo.faith.chosen")
        verseInArabic = d.object(forKey: "halo.verse.arabic") as? Bool
            ?? (Locale.preferredLanguages.first?.hasPrefix("ar") ?? false)
        hijriOffset = d.integer(forKey: FaithCalendar.hijriOffsetKey)
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        // After sleep, a trip or a time zone change: today's times again, without late alerts.
        let refresh: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                NSTimeZone.resetSystemTimeZone()
                self?.lastCheck = Date()
                self?.recompute()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil,
                                                          queue: .main, using: refresh)
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main, using: refresh)
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main, using: refresh)
        recompute()
    }

    /// Dev only: show the first-run chooser again.
    func resetChoice() {
        faithChosen = false
        UserDefaults.standard.set(false, forKey: "halo.faith.chosen")
    }

    func choose(_ faith: Faith) {
        faithChosen = true
        UserDefaults.standard.set(true, forKey: "halo.faith.chosen")
        self.faith = faith
    }

    func update(lat: Double, lon: Double, country: String? = nil, name: String? = nil) {
        location = (lat, lon)
        self.country = country
        placeName = name
        hasLocation = true
        recompute()
    }

    /// The method mosques use where you are: by the place's country, else the Mac's region.
    var recommendedMethod: PrayerMethod { PrayerMethod.recommended(forCountry: country ?? Self.regionCode) }

    /// The method actually used.
    var effectiveMethod: PrayerMethod { automaticMethod ? recommendedMethod : method }

    private static var regionCode: String? {
        if #available(macOS 13, *) { return Locale.current.region?.identifier }
        return Locale.current.regionCode
    }

    func offset(for name: String) -> Int { offsets[name] ?? 0 }

    func setOffset(_ minutes: Int, for name: String) {
        var new = offsets
        new[name] = minutes == 0 ? nil : minutes
        offsets = new
    }

    var next: Prayer? {
        today.first { $0.isPrayer && $0.time > Date() } ?? tomorrowFajr
    }

    /// Islamic times for today, used for Ramadan (imsak / iftar) whatever list is shown.
    var islamicToday: [Prayer] {
        guard let location else { return [] }
        return PrayerCalculator.times(for: Date(), lat: location.lat, lon: location.lon, method: effectiveMethod,
                                      hanafi: hanafi, offsets: offsets)
    }

    private func recompute() {
        let now = Date()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
        switch faith {
        case .islam:
            guard let location else {
                today = []
                tomorrowFajr = nil
                return
            }
            let m = effectiveMethod
            today = PrayerCalculator.times(for: now, lat: location.lat, lon: location.lon, method: m,
                                           hanafi: hanafi, offsets: offsets)
            tomorrowFajr = PrayerCalculator.times(for: tomorrow, lat: location.lat, lon: location.lon, method: m,
                                                  hanafi: hanafi, offsets: offsets).first
        case .christianity:
            today = PrayerCalculator.agpeya(for: now, lat: location?.lat, lon: location?.lon)
            tomorrowFajr = PrayerCalculator.agpeya(for: tomorrow, lat: location?.lat, lon: location?.lon).first
        case .none:
            today = location.map { PrayerCalculator.sun(for: now, lat: $0.lat, lon: $0.lon) } ?? []
            tomorrowFajr = nil
        }
    }

    private func check() {
        let now = Date()
        if let first = today.first, !Calendar.current.isDate(first.time, inSameDayAs: now) { recompute() }
        defer { lastCheck = now }
        guard alertsEnabled, faith != .none else { return }
        // Only right at the time: after sleep, missed prayers don't all pop up late.
        // No alert at midnight either: nobody wants the notch to light up while asleep.
        for prayer in today where prayer.isPrayer && prayer.name != "Midnight"
            && prayer.time > lastCheck && prayer.time <= now && now.timeIntervalSince(prayer.time) < 120 {
            onPrayerTime?(prayer)
        }
    }
}
