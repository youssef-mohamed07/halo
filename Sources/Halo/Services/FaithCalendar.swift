import Foundation

/// Dates, occasions and the daily verse for each faith. All computed on the Mac.
enum FaithCalendar {
    struct Occasion: Equatable {
        let title: String
        let arabic: String
        /// "in 40 days", "today", "day 4"…
        let detail: String
        let isOngoing: Bool
    }

    struct Verse {
        let arabic: String
        let english: String?
        let reference: String
        let arabicReference: String
    }

    // MARK: Dates

    static let hijriOffsetKey = "halo.hijri.offset"

    /// Today shifted by the Hijri adjustment (-2…+2 days), for local moon sighting.
    private static func hijriShifted(_ date: Date) -> Date {
        let days = UserDefaults.standard.integer(forKey: hijriOffsetKey)
        return Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func hijriDate(_ date: Date = Date(), arabic: Bool = true) -> String {
        format(hijriShifted(date), calendar: .islamicUmmAlQura, arabic: arabic) + (arabic ? " هـ" : " AH")
    }

    static func copticDate(_ date: Date = Date(), arabic: Bool = true) -> String {
        format(date, calendar: .coptic, arabic: arabic) + (arabic ? " ش" : " AM")
    }

    private static func format(_ date: Date, calendar: Calendar.Identifier, arabic: Bool) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: calendar)
        f.locale = Locale(identifier: arabic ? "ar" : "en")
        f.dateFormat = "d MMMM y"
        return f.string(from: date)
    }

    private static func days(from a: Date, to b: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: a), to: cal.startOfDay(for: b)).day ?? 0
    }

    private static func inDays(_ n: Int) -> String {
        n == 0 ? "today" : (n == 1 ? "tomorrow" : "in \(n) days")
    }

    // MARK: Islam

    /// Ramadan day N, or the next occasion (Ramadan, Eids, new year, Mawlid) with a countdown.
    static func islamicOccasion(_ date: Date = Date()) -> Occasion? {
        var hijri = Calendar(identifier: .islamicUmmAlQura)
        hijri.timeZone = .current
        let shifted = hijriShifted(date)
        let c = hijri.dateComponents([.month, .day], from: shifted)
        if c.month == 9, let day = c.day {
            return Occasion(title: "Ramadan · day \(day)", arabic: "رمضان · اليوم \(day)", detail: "", isOngoing: true)
        }
        let events: [(Int, Int, String, String)] = [
            (9, 1, "Ramadan", "رمضان"),
            (10, 1, "Eid al-Fitr", "عيد الفطر"),
            (12, 10, "Eid al-Adha", "عيد الأضحى"),
            (1, 1, "Islamic New Year", "رأس السنة الهجرية"),
            (3, 12, "Mawlid", "المولد النبوي"),
        ]
        // Counted in the adjusted calendar; the number of days until is the same either way.
        let today = Calendar.current.startOfDay(for: shifted)
        let upcoming = events.compactMap { month, day, title, arabic -> (Date, String, String)? in
            let match = DateComponents(month: month, day: day)
            if c.month == month && c.day == day { return (today, title, arabic) }
            guard let next = hijri.nextDate(after: today, matching: match, matchingPolicy: .nextTime) else { return nil }
            return (next, title, arabic)
        }
        guard let soonest = upcoming.min(by: { $0.0 < $1.0 }) else { return nil }
        let n = days(from: shifted, to: soonest.0)
        return Occasion(title: soonest.1, arabic: soonest.2, detail: inDays(n), isOngoing: n == 0)
    }

    // MARK: Christianity (Coptic Orthodox)

    /// Orthodox Easter (Julian computus), as a Gregorian date. Valid 1900–2099.
    static func orthodoxEaster(_ year: Int) -> Date? {
        let a = year % 4, b = year % 7, c = year % 19
        let d = (19 * c + 15) % 30
        let e = (2 * a + 4 * b - d + 34) % 7
        let month = (d + e + 114) / 31
        let day = ((d + e + 114) % 31) + 1
        guard let julian = Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        return Calendar.current.date(byAdding: .day, value: 13, to: julian)
    }

    private struct Span {
        let start: Date
        let end: Date
        let title: String
        let arabic: String
    }

    private static func christianYear(_ year: Int) -> (feasts: [(Date, String, String)], fasts: [Span]) {
        let cal = Calendar.current
        func date(_ m: Int, _ d: Int, _ y: Int = year) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d)) ?? Date.distantPast
        }
        guard let easter = orthodoxEaster(year) else { return ([], []) }
        func e(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: easter) ?? easter }
        let feasts: [(Date, String, String)] = [
            (date(1, 7), "Christmas", "عيد الميلاد المجيد"),
            (date(1, 19), "Theophany", "عيد الغطاس"),
            (e(-7), "Palm Sunday", "أحد الشعانين"),
            (easter, "Easter", "عيد القيامة المجيد"),
            (e(1), "Sham El-Nessim", "شم النسيم"),
            (e(39), "Ascension", "عيد الصعود"),
            (e(49), "Pentecost", "عيد العنصرة"),
            (date(7, 12), "Feast of the Apostles", "عيد الرسل"),
            (date(8, 22), "Feast of the Virgin Mary", "عيد السيدة العذراء"),
            (date(9, 11), "Nayrouz", "عيد النيروز"),
            (date(9, 27), "Feast of the Cross", "عيد الصليب"),
        ]
        let fasts: [Span] = [
            Span(start: e(-69), end: e(-67), title: "Jonah's Fast", arabic: "صوم يونان"),
            Span(start: e(-55), end: e(-1), title: "Great Lent", arabic: "الصوم الكبير"),
            Span(start: e(50), end: date(7, 11), title: "Apostles' Fast", arabic: "صوم الرسل"),
            Span(start: date(8, 7), end: date(8, 21), title: "Virgin Mary's Fast", arabic: "صوم العذراء"),
            Span(start: date(11, 25), end: date(1, 6, year + 1), title: "Nativity Fast", arabic: "صوم الميلاد"),
        ]
        return (feasts, fasts)
    }

    /// Today's fast (with its day number) or feast, otherwise the next feast with a countdown.
    static func christianOccasion(_ date: Date = Date()) -> Occasion? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: date)
        let year = cal.component(.year, from: date)
        let years = [year - 1, year, year + 1].map(christianYear)
        let feasts = years.flatMap(\.feasts)
        let fasts = years.flatMap(\.fasts)

        if let feast = feasts.first(where: { cal.isDate($0.0, inSameDayAs: today) }) {
            return Occasion(title: feast.1, arabic: feast.2, detail: "today", isOngoing: true)
        }
        if let fast = fasts.first(where: { today >= cal.startOfDay(for: $0.start) && today <= cal.startOfDay(for: $0.end) }) {
            let day = days(from: fast.start, to: today) + 1
            return Occasion(title: "\(fast.title) · day \(day)", arabic: "\(fast.arabic) · اليوم \(day)", detail: "", isOngoing: true)
        }
        guard let next = feasts.filter({ $0.0 > today }).min(by: { $0.0 < $1.0 }) else { return nil }
        return Occasion(title: next.1, arabic: next.2, detail: inDays(days(from: today, to: next.0)), isOngoing: false)
    }

    /// The next feast, even during a fast (shown as a second line).
    static func nextChristianFeast(_ date: Date = Date()) -> Occasion? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: date)
        let year = cal.component(.year, from: date)
        let feasts = [year, year + 1].map(christianYear).flatMap(\.feasts)
        guard let next = feasts.filter({ $0.0 > today }).min(by: { $0.0 < $1.0 }) else { return nil }
        return Occasion(title: next.1, arabic: next.2, detail: inDays(days(from: today, to: next.0)), isOngoing: false)
    }

    // MARK: Verse of the day

    static func verse(for faith: Faith, date: Date = Date()) -> Verse? {
        let day = Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 1
        switch faith {
        case .islam: return ayat[day % ayat.count]
        case .christianity: return bible[day % bible.count]
        case .none: return nil
        }
    }

    /// Short, well-known ayat, shown in Arabic.
    private static let ayat: [Verse] = [
        Verse(arabic: "فإن مع العسر يسرا", english: nil, reference: "Ash-Sharh 94:5", arabicReference: "الشرح ٥"),
        Verse(arabic: "ألا بذكر الله تطمئن القلوب", english: nil, reference: "Ar-Ra'd 13:28", arabicReference: "الرعد ٢٨"),
        Verse(arabic: "ومن يتوكل على الله فهو حسبه", english: nil, reference: "At-Talaq 65:3", arabicReference: "الطلاق ٣"),
        Verse(arabic: "لا يكلف الله نفسا إلا وسعها", english: nil, reference: "Al-Baqarah 2:286", arabicReference: "البقرة ٢٨٦"),
        Verse(arabic: "فاذكروني أذكركم", english: nil, reference: "Al-Baqarah 2:152", arabicReference: "البقرة ١٥٢"),
        Verse(arabic: "وقل رب زدني علما", english: nil, reference: "Ta-Ha 20:114", arabicReference: "طه ١١٤"),
        Verse(arabic: "إن الله مع الصابرين", english: nil, reference: "Al-Baqarah 2:153", arabicReference: "البقرة ١٥٣"),
        Verse(arabic: "ادعوني أستجب لكم", english: nil, reference: "Ghafir 40:60", arabicReference: "غافر ٦٠"),
        Verse(arabic: "وهو معكم أين ما كنتم", english: nil, reference: "Al-Hadid 57:4", arabicReference: "الحديد ٤"),
        Verse(arabic: "ولسوف يعطيك ربك فترضى", english: nil, reference: "Ad-Duha 93:5", arabicReference: "الضحى ٥"),
        Verse(arabic: "وقولوا للناس حسنا", english: nil, reference: "Al-Baqarah 2:83", arabicReference: "البقرة ٨٣"),
        Verse(arabic: "لا تقنطوا من رحمة الله", english: nil, reference: "Az-Zumar 39:53", arabicReference: "الزمر ٥٣"),
        Verse(arabic: "وإذا سألك عبادي عني فإني قريب", english: nil, reference: "Al-Baqarah 2:186", arabicReference: "البقرة ١٨٦"),
        Verse(arabic: "حسبنا الله ونعم الوكيل", english: nil, reference: "Al Imran 3:173", arabicReference: "آل عمران ١٧٣"),
        Verse(arabic: "إن الله يحب المحسنين", english: nil, reference: "Al-Baqarah 2:195", arabicReference: "البقرة ١٩٥"),
        Verse(arabic: "فاصبر صبرا جميلا", english: nil, reference: "Al-Ma'arij 70:5", arabicReference: "المعارج ٥"),
        Verse(arabic: "والله خير الرازقين", english: nil, reference: "Al-Jumu'ah 62:11", arabicReference: "الجمعة ١١"),
        Verse(arabic: "ربنا آتنا في الدنيا حسنة وفي الآخرة حسنة وقنا عذاب النار", english: nil,
              reference: "Al-Baqarah 2:201", arabicReference: "البقرة ٢٠١"),
    ]

    /// Short, well-known verses: Arabic (Van Dyke) and English (KJV), both public domain.
    private static let bible: [Verse] = [
        Verse(arabic: "لأنه هكذا أحب الله العالم حتى بذل ابنه الوحيد، لكي لا يهلك كل من يؤمن به، بل تكون له الحياة الأبدية",
              english: "For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish, but have everlasting life.",
              reference: "John 3:16", arabicReference: "يوحنا ٣: ١٦"),
        Verse(arabic: "الرب راعي فلا يعوزني شيء", english: "The LORD is my shepherd; I shall not want.",
              reference: "Psalm 23:1", arabicReference: "مزمور ٢٣: ١"),
        Verse(arabic: "أستطيع كل شيء في المسيح الذي يقويني", english: "I can do all things through Christ which strengtheneth me.",
              reference: "Philippians 4:13", arabicReference: "فيلبي ٤: ١٣"),
        Verse(arabic: "تعالوا إلي يا جميع المتعبين والثقيلي الأحمال، وأنا أريحكم",
              english: "Come unto me, all ye that labour and are heavy laden, and I will give you rest.",
              reference: "Matthew 11:28", arabicReference: "متى ١١: ٢٨"),
        Verse(arabic: "سلاما أترك لكم. سلامي أعطيكم", english: "Peace I leave with you, my peace I give unto you.",
              reference: "John 14:27", arabicReference: "يوحنا ١٤: ٢٧"),
        Verse(arabic: "المحبة تتأنى وترفق", english: "Charity suffereth long, and is kind.",
              reference: "1 Corinthians 13:4", arabicReference: "كورنثوس الأولى ١٣: ٤"),
        Verse(arabic: "افرحوا في الرب كل حين، وأقول أيضا: افرحوا", english: "Rejoice in the Lord alway: and again I say, Rejoice.",
              reference: "Philippians 4:4", arabicReference: "فيلبي ٤: ٤"),
        Verse(arabic: "أنا هو الطريق والحق والحياة", english: "I am the way, the truth, and the life.",
              reference: "John 14:6", arabicReference: "يوحنا ١٤: ٦"),
        Verse(arabic: "لكن اطلبوا أولا ملكوت الله وبره، وهذه كلها تزاد لكم",
              english: "But seek ye first the kingdom of God, and his righteousness; and all these things shall be added unto you.",
              reference: "Matthew 6:33", arabicReference: "متى ٦: ٣٣"),
        Verse(arabic: "الرب نوري وخلاصي، ممن أخاف؟", english: "The LORD is my light and my salvation; whom shall I fear?",
              reference: "Psalm 27:1", arabicReference: "مزمور ٢٧: ١"),
        Verse(arabic: "أنا هو نور العالم", english: "I am the light of the world.",
              reference: "John 8:12", arabicReference: "يوحنا ٨: ١٢"),
        Verse(arabic: "طوبى لصانعي السلام، لأنهم أبناء الله يدعون",
              english: "Blessed are the peacemakers: for they shall be called the children of God.",
              reference: "Matthew 5:9", arabicReference: "متى ٥: ٩"),
        Verse(arabic: "الله محبة", english: "God is love.", reference: "1 John 4:8", arabicReference: "يوحنا الأولى ٤: ٨"),
        Verse(arabic: "ونحن نعلم أن كل الأشياء تعمل معا للخير للذين يحبون الله",
              english: "And we know that all things work together for good to them that love God.",
              reference: "Romans 8:28", arabicReference: "رومية ٨: ٢٨"),
        Verse(arabic: "سراج لرجلي كلامك ونور لسبيلي", english: "Thy word is a lamp unto my feet, and a light unto my path.",
              reference: "Psalm 119:105", arabicReference: "مزمور ١١٩: ١٠٥"),
        Verse(arabic: "توكل على الرب بكل قلبك، وعلى فهمك لا تعتمد",
              english: "Trust in the LORD with all thine heart; and lean not unto thine own understanding.",
              reference: "Proverbs 3:5", arabicReference: "أمثال ٣: ٥"),
        Verse(arabic: "لا تخف لأني معك", english: "Fear thou not; for I am with thee.",
              reference: "Isaiah 41:10", arabicReference: "إشعياء ٤١: ١٠"),
        Verse(arabic: "الله لنا ملجأ وقوة. عونا في الضيقات وجد شديدا",
              english: "God is our refuge and strength, a very present help in trouble.",
              reference: "Psalm 46:1", arabicReference: "مزمور ٤٦: ١"),
        Verse(arabic: "تشدد وتشجع. لا ترهب ولا ترتعب", english: "Be strong and of a good courage; be not afraid.",
              reference: "Joshua 1:9", arabicReference: "يشوع ١: ٩"),
        Verse(arabic: "هذا هو اليوم الذي صنعه الرب، نبتهج ونفرح فيه",
              english: "This is the day which the LORD hath made; we will rejoice and be glad in it.",
              reference: "Psalm 118:24", arabicReference: "مزمور ١١٨: ٢٤"),
        Verse(arabic: "أنتم نور العالم", english: "Ye are the light of the world.",
              reference: "Matthew 5:14", arabicReference: "متى ٥: ١٤"),
        Verse(arabic: "صلوا بلا انقطاع", english: "Pray without ceasing.",
              reference: "1 Thessalonians 5:17", arabicReference: "تسالونيكي الأولى ٥: ١٧"),
    ]
}
