import AppKit

@MainActor
final class FocusTimer: ObservableObject {
    enum State { case idle, running, paused, finished }

    struct DayStat: Identifiable {
        let id: String
        let label: String
        let minutes: Double
        let isToday: Bool
    }

    nonisolated static let shortcutOn = "Halo Focus On"
    nonisolated static let shortcutOff = "Halo Focus Off"

    @Published private(set) var state: State = .idle
    @Published private(set) var duration: TimeInterval
    @Published private(set) var remaining: TimeInterval
    /// Turn on Do Not Disturb (through two Shortcuts) while a session runs.
    @Published var dndEnabled = UserDefaults.standard.bool(forKey: "halo.focus.dnd") {
        didSet {
            UserDefaults.standard.set(dndEnabled, forKey: "halo.focus.dnd")
            if dndEnabled { checkShortcuts() }
        }
    }
    @Published private(set) var shortcutsReady = false
    @Published private(set) var todayMinutes: Double = 0
    @Published private(set) var todaySessions = 0
    @Published private(set) var week: [DayStat] = []
    var onFinish: (() -> Void)?

    private var endDate: Date?
    private var segmentStart: Date?
    private var ticker: Timer?
    private var dndActive = false

    init() {
        let saved = UserDefaults.standard.double(forKey: "halo.timer.duration")
        let initial = saved > 0 ? saved : 25 * 60
        duration = initial
        remaining = initial
        loadStats()
        if dndEnabled { checkShortcuts() }
    }

    var isActive: Bool { state == .running || state == .paused }
    var progress: Double { duration > 0 ? 1 - remaining / duration : 0 }

    var stateLabel: String {
        switch state {
        case .idle: return "Ready"
        case .running: return "Focusing"
        case .paused: return "Paused"
        case .finished: return "Done"
        }
    }

    func set(minutes: Int) {
        reset()
        duration = TimeInterval(minutes * 60)
        remaining = duration
        UserDefaults.standard.set(duration, forKey: "halo.timer.duration")
    }

    func start() {
        if state == .idle || state == .finished { remaining = duration }
        endDate = Date().addingTimeInterval(remaining)
        segmentStart = Date()
        state = .running
        stopTicker()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
        if dndEnabled && shortcutsReady && !dndActive {
            Self.runShortcut(Self.shortcutOn)
            dndActive = true
        }
    }

    func pause() {
        guard state == .running, let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        state = .paused
        stopTicker()
        recordSegment()
    }

    func reset() {
        if state == .running { recordSegment() }
        stopTicker()
        remaining = duration
        state = .idle
        endFocusMode()
    }

    private func tick() {
        guard let endDate else { return }
        let left = max(0, endDate.timeIntervalSinceNow)
        if Int(left.rounded(.up)) != Int(remaining.rounded(.up)) { remaining = left }
        if left <= 0 {
            remaining = 0
            stopTicker()
            recordSegment()
            addSession()
            state = .finished
            endFocusMode()
            NSSound(named: "Glass")?.play()
            onFinish?()
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func endFocusMode() {
        guard dndActive else { return }
        Self.runShortcut(Self.shortcutOff)
        dndActive = false
    }

    // MARK: Shortcuts

    func checkShortcuts() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            task.arguments = ["list"]
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = FileHandle.nullDevice
            var names: [String] = []
            if (try? task.run()) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                names = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
            }
            let ready = names.contains(Self.shortcutOn) && names.contains(Self.shortcutOff)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.shortcutsReady = ready } }
        }
    }

    func openShortcutsApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
    }

    nonisolated private static func runShortcut(_ name: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        task.arguments = ["run", name]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try? task.run()
    }

    // MARK: Stats

    private static let secondsKey = "halo.focus.seconds"
    private static let sessionsKey = "halo.focus.sessions"

    private static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func recordSegment() {
        guard let start = segmentStart else { return }
        segmentStart = nil
        let seconds = Date().timeIntervalSince(start)
        guard seconds > 5 else { return }
        var all = UserDefaults.standard.dictionary(forKey: Self.secondsKey) as? [String: Double] ?? [:]
        all[Self.dayKey(Date()), default: 0] += seconds
        UserDefaults.standard.set(all, forKey: Self.secondsKey)
        loadStats()
    }

    private func addSession() {
        var all = UserDefaults.standard.dictionary(forKey: Self.sessionsKey) as? [String: Int] ?? [:]
        all[Self.dayKey(Date()), default: 0] += 1
        UserDefaults.standard.set(all, forKey: Self.sessionsKey)
        loadStats()
    }

    private func loadStats() {
        let seconds = UserDefaults.standard.dictionary(forKey: Self.secondsKey) as? [String: Double] ?? [:]
        let sessions = UserDefaults.standard.dictionary(forKey: Self.sessionsKey) as? [String: Int] ?? [:]
        let today = Date()
        let key = Self.dayKey(today)
        todayMinutes = (seconds[key] ?? 0) / 60
        todaySessions = sessions[key] ?? 0
        let cal = Calendar.current
        let f = DateFormatter()
        f.dateFormat = "EEEEE"
        week = (0..<7).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let k = Self.dayKey(day)
            return DayStat(id: k, label: f.string(from: day), minutes: (seconds[k] ?? 0) / 60, isToday: offset == 0)
        }
    }

    /// Sample stats for screenshots; not saved.
    func loadDemo() {
        todayMinutes = 105
        todaySessions = 4
        let minutes: [Double] = [50, 75, 25, 100, 60, 125, 105]
        week = week.enumerated().map { i, day in
            DayStat(id: day.id, label: day.label, minutes: minutes[i % minutes.count], isToday: day.isToday)
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func minutesText(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }
}
