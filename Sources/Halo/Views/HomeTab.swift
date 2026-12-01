import SwiftUI

// MARK: Now Playing

struct HomeTab: View {
    @ObservedObject var media: MediaController
    @State private var scrub: Double?

    var body: some View {
        HStack(spacing: 24) {
            cover
            VStack(alignment: .leading, spacing: 9) {
                titleRow
                if media.hasTrack && media.duration > 0 { scrubber }
                controlsRow
                volumeRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }

    private var cover: some View {
        ZStack(alignment: .bottomTrailing) {
            ArtworkView(image: media.artwork, size: 158, radius: 24)
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.05)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                .shadow(color: media.accentColors[0].opacity(0.75), radius: 28, y: 10)
                .scaleEffect(media.isPlaying ? 1 : 0.92)
                .animation(.spring(response: 0.5, dampingFraction: 0.6), value: media.isPlaying)
            if let source = media.source, let icon = source.icon {
                Button { source.activate() } label: {
                    Image(nsImage: icon).resizable().frame(width: 34, height: 34)
                        .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
                }
                .buttonStyle(PressableStyle())
                .offset(x: 10, y: 10)
                .help("Open \(source.name)")
            }
        }
    }

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(media.hasTrack ? media.title : "Nothing playing")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                Text(media.hasTrack ? media.artist : "Play something in any app: Music, Spotify, YouTube, VLC…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if media.isPlaying {
                AudioBars(isPlaying: true, color: media.accentColors[0]).frame(width: 22, height: 16)
            }
            if let fav = media.isFavorite {
                IconToggle(symbol: fav ? "heart.fill" : "heart", isOn: fav, tint: .pink, size: 15) {
                    media.toggleFavorite()
                }
                .help(fav ? "Remove from favorites" : "Favorite")
            }
        }
    }

    private var scrubber: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let fraction = scrub ?? (media.duration > 0 ? media.elapsed / media.duration : 0)
            let shown = fraction * media.duration
            VStack(spacing: 3) {
                GlassSlider(value: fraction, colors: media.accentColors,
                            onChange: { scrub = $0 },
                            onCommit: { value in
                                media.seek(to: value * media.duration)
                                scrub = nil
                            })
                HStack {
                    Text(Self.time(shown))
                    Spacer()
                    Text("-" + Self.time(max(0, media.duration - shown)))
                }
                .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(scrub == nil ? 0.55 : 0.9))
            }
        }
    }

    private var controlsRow: some View {
        HStack(spacing: 0) {
            IconToggle(symbol: "shuffle", isOn: media.shuffle, tint: media.accentColors[0]) { media.toggleShuffle() }
                .help("Shuffle")
                .opacity(media.canShuffle ? 1 : 0)
                .disabled(!media.canShuffle)
            Spacer(minLength: 4)
            ControlButton(symbol: "gobackward.15", size: 15) { media.skip(by: -15) }.help("Back 15 seconds")
            ControlButton(symbol: "backward.fill", size: 17) { media.previous() }
            PlayButton(isPlaying: media.isPlaying, colors: media.accentColors) { media.playPause() }
                .padding(.horizontal, 6)
            ControlButton(symbol: "forward.fill", size: 17) { media.next() }
            ControlButton(symbol: "goforward.15", size: 15) { media.skip(by: 15) }.help("Forward 15 seconds")
            Spacer(minLength: 4)
            IconToggle(symbol: media.repeatMode == .one ? "repeat.1" : "repeat",
                       isOn: media.repeatMode != .off, tint: media.accentColors[0]) { media.cycleRepeat() }
                .help("Repeat")
                .opacity(media.canRepeat ? 1 : 0)
                .disabled(!media.canRepeat)
        }
    }

    private var volumeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
            GlassSlider(value: media.volume / 100, colors: [.white, .white.opacity(0.75)],
                        onChange: { media.setVolume($0 * 100, commit: false) },
                        onCommit: { media.setVolume($0 * 100, commit: true) })
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
        }
        .help(media.volumeIsSystem ? "Mac volume" : "\(media.source?.name ?? "App") volume")
        .opacity(media.source == nil ? 0.4 : 1)
        .disabled(media.source == nil)
    }

    static func time(_ t: Double) -> String {
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: Today (date, weather, prayer times, events)

struct TodayTab: View {
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var weather: WeatherService
    @ObservedObject var prayers: PrayerStore

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Date.now, format: .dateTime.weekday(.wide))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(NotchTab.calendar.accent)
                Text(Date.now, format: .dateTime.day())
                    .font(.system(size: 50, weight: .heavy, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: [.white, NotchTab.calendar.colors[2]],
                                                    startPoint: .top, endPoint: .bottom))
                    .shadow(color: NotchTab.calendar.accent.opacity(0.6), radius: 14)
                Text(Date.now, format: .dateTime.month(.wide).year())
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                FaithDateLine(prayers: prayers)
                Spacer(minLength: 6)
                WeatherBlock(weather: weather)
            }
            .frame(width: 160, alignment: .leading)

            FaithCard(prayers: prayers)
                .frame(width: 236)

            VStack(alignment: .leading, spacing: 7) {
                if prayers.faithChosen, let verse = FaithCalendar.verse(for: prayers.faith) {
                    VerseCard(verse: verse, faith: prayers.faith, arabic: prayers.faith == .islam || prayers.verseInArabic)
                }
                switch calendar.access {
                case .granted:
                    if calendar.events.isEmpty {
                        EmptyState(symbol: "checkmark.seal.fill", title: "You're free",
                                   subtitle: "Nothing on your calendar for today or tomorrow.")
                    } else {
                        ForEach(calendar.events.prefix(prayers.faithChosen && prayers.faith != .none ? 2 : 4)) { EventRow(event: $0) }
                        Spacer(minLength: 0)
                    }
                case .denied:
                    EmptyState(symbol: "calendar.badge.exclamationmark", title: "Calendar access is off",
                               subtitle: "Turn it on in System Settings › Privacy & Security › Calendars.")
                case .unknown:
                    VStack(spacing: 12) {
                        Text("See your next events here, and get a heads-up 5 minutes before meetings.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                        PillButton(title: "Show my calendar", symbol: "calendar", prominent: true,
                                   tint: NotchTab.calendar.accent) { calendar.requestAccess() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct WeatherBlock: View {
    @ObservedObject var weather: WeatherService
    @State private var city = ""

    var body: some View {
        switch weather.status {
        case let status where status == .needsCity || (status == .failed && weather.temperature == nil):
            VStack(alignment: .leading, spacing: 5) {
                Text("Weather for…").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                TextField("Your city", text: $city)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .background(Capsule().fill(.white.opacity(0.1)))
                    .onSubmit { weather.setCity(city) }
            }
        default:
            if let temp = weather.temperature {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Image(systemName: weather.symbol)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 26))
                            .shadow(color: .yellow.opacity(0.4), radius: 8)
                        Text("\(Int(temp.rounded()))°")
                            .font(.system(size: 26, weight: .heavy, design: .rounded))
                    }
                    Text([weather.condition,
                          weather.high.map { "↑\(Int($0.rounded()))°" } ?? "",
                          weather.low.map { "↓\(Int($0.rounded()))°" } ?? ""]
                        .filter { !$0.isEmpty }.joined(separator: "  "))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    if let place = weather.place {
                        Label(place.name, systemImage: "location.fill")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                            .contextMenu { Button("Change city") { weather.forgetCity() } }
                    }
                }
            } else {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Weather…").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }
}

/// Daily prayers for the faith the user picked, or neutral sun times and world clocks.
struct FaithCard: View {
    @ObservedObject var prayers: PrayerStore

    var body: some View {
        GlassCard(tint: tint) {
            Group {
                if !prayers.faithChosen {
                    FaithChooser(prayers: prayers)
                } else {
                    switch prayers.faith {
                    case .islam, .christianity: PrayerList(prayers: prayers)
                    case .none: SunAndClocks(prayers: prayers)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var tint: Color {
        guard prayers.faithChosen else { return .white }
        switch prayers.faith {
        case .islam: return Color(red: 0.1, green: 0.75, blue: 0.55)
        case .christianity: return Color(red: 0.95, green: 0.7, blue: 0.25)
        case .none: return Color(red: 0.3, green: 0.6, blue: 1)
        }
    }
}

/// First time only: asks which daily prayers to show. Nothing is assumed.
struct FaithChooser: View {
    @ObservedObject var prayers: PrayerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Daily prayers")
                .font(.system(size: 12.5, weight: .bold))
            Text("Show prayer times in the notch? Pick yours; you can change it anytime from the … menu.")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            FaithOption(symbol: "moon.stars.fill", title: "Islam", subtitle: "مواعيد الصلاة",
                        colors: [Color(red: 0.1, green: 0.75, blue: 0.55), Color(red: 0.2, green: 0.5, blue: 0.9)]) {
                prayers.choose(.islam)
            }
            FaithOption(symbol: "cross.fill", title: "Christianity", subtitle: "صلوات الأجبية",
                        colors: [Color(red: 0.95, green: 0.7, blue: 0.25), Color(red: 0.75, green: 0.35, blue: 0.9)]) {
                prayers.choose(.christianity)
            }
            FaithOption(symbol: "sun.horizon.fill", title: "None", subtitle: "Sun & world clock",
                        colors: [Color(red: 0.3, green: 0.6, blue: 1), Color(red: 0.2, green: 0.85, blue: 0.9)]) {
                prayers.choose(.none)
            }
        }
    }
}

struct FaithOption: View {
    let symbol: String
    let title: String
    let subtitle: String
    let colors: [Color]
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .shadow(color: colors[0].opacity(0.6), radius: 4)
                Text(title).font(.system(size: 11.5, weight: .bold))
                Spacer(minLength: 4)
                Text(subtitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(hover ? 0.14 : 0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
    }
}

/// Islamic prayer times or Coptic Agpeya hours, with the next one highlighted.
struct PrayerList: View {
    @ObservedObject var prayers: PrayerStore

    var body: some View {
        let christian = prayers.faith == .christianity
        let colors = christian
            ? [Color(red: 0.95, green: 0.7, blue: 0.25), Color(red: 0.75, green: 0.35, blue: 0.9)]
            : [Color(red: 0.1, green: 0.75, blue: 0.55), Color(red: 0.2, green: 0.5, blue: 0.9)]
        if prayers.today.isEmpty {
            EmptyState(symbol: "moon.stars", title: "Prayer times",
                       subtitle: "Allow location or type your city under the weather.")
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let next = prayers.next
                VStack(alignment: .leading, spacing: christian ? 1 : 3) {
                    HStack {
                        Label(christian ? "Agpeya" : "Prayer times" + (prayers.placeName.map { " · \($0)" } ?? ""),
                              systemImage: christian ? "cross.fill" : "moon.stars.fill")
                            .font(.system(size: 11.5, weight: .bold))
                            .lineLimit(1)
                            .help(christian ? "" : prayers.effectiveMethod.label)
                        Spacer()
                        if let next {
                            Text("\(next.name) in \(PrayerList.countdown(to: next.time, from: context.date))")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(colors[0])
                        }
                    }
                    .padding(.bottom, 3)
                    ForEach(prayers.today) { prayer in
                        PrayerRow(prayer: prayer, isNext: prayer == next,
                                  isPast: prayer.time < context.date && prayer != next,
                                  colors: colors, height: christian ? 19 : 20)
                    }
                }
            }
        }
    }

    static func countdown(to date: Date, from now: Date) -> String {
        let minutes = max(0, Int(date.timeIntervalSince(now) / 60))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}

/// For "None": sunrise, sunset, day length, and the time in a few cities.
struct SunAndClocks: View {
    @ObservedObject var prayers: PrayerStore
    private let cities: [(String, String)] = [
        ("London", "Europe/London"), ("New York", "America/New_York"),
        ("Dubai", "Asia/Dubai"), ("Tokyo", "Asia/Tokyo"),
    ]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 5) {
                if prayers.today.count == 2 {
                    let rise = prayers.today[0].time, set = prayers.today[1].time
                    HStack(spacing: 14) {
                        SunStat(symbol: "sunrise.fill", label: "Sunrise", time: rise)
                        SunStat(symbol: "sunset.fill", label: "Sunset", time: set)
                    }
                    let minutes = Int(set.timeIntervalSince(rise) / 60)
                    Text("\(minutes / 60)h \(minutes % 60)m of daylight")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                    Divider().overlay(.white.opacity(0.1))
                } else {
                    Label("World clock", systemImage: "globe.europe.africa.fill")
                        .font(.system(size: 11.5, weight: .bold))
                }
                ForEach(cities, id: \.0) { city, zone in
                    HStack {
                        Text(city).font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                        Text(Self.time(context.date, zone))
                            .font(.system(size: 11.5, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
            }
        }
    }

    static func time(_ date: Date, _ zone: String) -> String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: zone)
        f.timeStyle = .short
        return f.string(from: date)
    }
}

struct SunStat: View {
    let symbol: String
    let label: String
    let time: Date

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: 18))
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                Text(time.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
            }
        }
    }
}

/// Hijri or Coptic date and the current or next occasion, under the Gregorian date.
struct FaithDateLine: View {
    @ObservedObject var prayers: PrayerStore

    var body: some View {
        if prayers.faithChosen && prayers.faith != .none {
            let islam = prayers.faith == .islam
            VStack(alignment: .leading, spacing: 4) {
                Text(islam ? FaithCalendar.hijriDate() : FaithCalendar.copticDate())
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                if let occasion = islam ? FaithCalendar.islamicOccasion() : FaithCalendar.christianOccasion() {
                    OccasionChip(occasion: occasion, tint: islam ? Color(red: 0.1, green: 0.8, blue: 0.6) : Color(red: 0.95, green: 0.7, blue: 0.25))
                }
                if islam, let ramadan = ramadanLine {
                    Text(ramadan)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(.top, 4)
        }
    }

    /// During Ramadan: imsak and iftar times.
    private var ramadanLine: String? {
        guard FaithCalendar.islamicOccasion()?.title.hasPrefix("Ramadan ·") == true else { return nil }
        let times = prayers.islamicToday
        guard times.count == 6 else { return nil }
        let imsak = times[0].time.addingTimeInterval(-10 * 60).formatted(date: .omitted, time: .shortened)
        let iftar = times[4].time.formatted(date: .omitted, time: .shortened)
        return "Imsak \(imsak) · Iftar \(iftar)"
    }
}

struct OccasionChip: View {
    let occasion: FaithCalendar.Occasion
    let tint: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: occasion.isOngoing ? "sparkles" : "calendar.badge.clock")
                .font(.system(size: 9, weight: .bold))
            Text(occasion.detail.isEmpty ? occasion.title : "\(occasion.title) \(occasion.detail)")
                .font(.system(size: 10, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(Capsule().fill(tint.opacity(occasion.isOngoing ? 0.55 : 0.25)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.6), lineWidth: 0.7))
        .help(occasion.arabic)
    }
}

/// Verse of the day (Bible) or ayah of the day (Quran).
struct VerseCard: View {
    let verse: FaithCalendar.Verse
    let faith: Faith
    let arabic: Bool

    var body: some View {
        let tint = faith == .islam ? Color(red: 0.1, green: 0.8, blue: 0.6) : Color(red: 0.95, green: 0.7, blue: 0.25)
        VStack(alignment: arabic ? .trailing : .leading, spacing: 3) {
            Text(arabic ? verse.arabic : (verse.english ?? verse.arabic))
                .font(.system(size: arabic ? 12.5 : 11.5, weight: .semibold))
                .multilineTextAlignment(arabic ? .trailing : .leading)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            Text(arabic ? verse.arabicReference : verse.reference)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: arabic ? .trailing : .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity(0.35), lineWidth: 0.7))
    }
}

struct PrayerRow: View {
    let prayer: Prayer
    let isNext: Bool
    let isPast: Bool
    var colors: [Color] = [Color(red: 0.1, green: 0.75, blue: 0.55), Color(red: 0.2, green: 0.5, blue: 0.9)]
    var height: CGFloat = 20

    var body: some View {
        HStack(spacing: 6) {
            Text(prayer.name)
                .font(.system(size: 11.5, weight: isNext ? .heavy : .semibold))
            Text(prayer.arabic)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
            Spacer()
            Text(prayer.time.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 11.5, weight: isNext ? .heavy : .medium, design: .rounded).monospacedDigit())
        }
        .padding(.horizontal, 7)
        .frame(height: height)
        .background {
            if isNext {
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .shadow(color: colors[0].opacity(0.6), radius: 6)
            }
        }
        .opacity(isPast ? 0.45 : (prayer.isPrayer ? 1 : 0.7))
    }
}

struct EventRow: View {
    let event: CalendarEvent

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(nsColor: event.color))
                .frame(width: 4, height: 32)
                .shadow(color: Color(nsColor: event.color).opacity(0.8), radius: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(event.timeText)
                    .font(.system(size: 11, weight: event.isSoon ? .bold : .regular))
                    .foregroundStyle(event.isSoon ? Color.orange : Color.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.07)))
    }
}
