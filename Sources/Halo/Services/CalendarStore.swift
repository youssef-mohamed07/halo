import AppKit
import EventKit

struct CalendarEvent: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: NSColor
    /// Zoom / Meet / Teams / Webex / FaceTime link found in the event, if any.
    let link: URL?

    var timeText: String {
        let now = Date()
        let cal = Calendar.current
        if isAllDay { return cal.isDateInToday(start) || start < now ? "All day" : "Tomorrow · All day" }
        let time = start.formatted(date: .omitted, time: .shortened)
        if start <= now { return "Now · until \(end.formatted(date: .omitted, time: .shortened))" }
        let minutes = Int(start.timeIntervalSince(now) / 60)
        if minutes < 60 { return "In \(max(minutes, 1)) min · \(time)" }
        if cal.isDateInToday(start) { return time }
        if cal.isDateInTomorrow(start) { return "Tomorrow · \(time)" }
        return start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    var isSoon: Bool {
        !isAllDay && start > Date() && start.timeIntervalSinceNow < 15 * 60
    }
}

@MainActor
final class CalendarStore: ObservableObject {
    enum Access { case unknown, granted, denied }

    @Published private(set) var events: [CalendarEvent] = []
    @Published private(set) var access: Access = .unknown
    /// Called once per event, about 5 minutes before it starts.
    var onUpcoming: ((CalendarEvent) -> Void)?
    private var alerted = Set<String>()
    private let store = EKEventStore()
    private var timer: Timer?

    init() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            access = .granted
            reload()
        case .notDetermined:
            access = .unknown
        default:
            access = .denied
        }
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func requestAccess() {
        let done: EKEventStoreRequestAccessCompletionHandler = { [weak self] granted, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.access = granted ? .granted : .denied
                    if granted { self?.reload() }
                }
            }
        }
        if #available(macOS 14, *) {
            store.requestFullAccessToEvents(completion: done)
        } else {
            store.requestAccess(to: .event, completion: done)
        }
    }

    func reload() {
        guard access == .granted else { return }
        let now = Date()
        let cal = Calendar.current
        guard let end = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now)) else { return }
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        events = store.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(6)
            .map {
                CalendarEvent(id: "\($0.eventIdentifier ?? UUID().uuidString)-\($0.startDate.timeIntervalSince1970)",
                              title: $0.title ?? "Untitled",
                              start: $0.startDate,
                              end: $0.endDate,
                              isAllDay: $0.isAllDay,
                              color: $0.calendar?.color ?? .systemBlue,
                              link: Self.meetingLink($0))
            }
        for event in events where !event.isAllDay && !alerted.contains(event.id) {
            let lead = event.start.timeIntervalSince(now)
            if lead > 0 && lead <= 5 * 60 + 30 {
                alerted.insert(event.id)
                onUpcoming?(event)
            }
        }
    }

    /// Sample events for screenshots; not saved.
    func loadDemo() {
        let now = Date()
        access = .granted
        events = [
            CalendarEvent(id: "d1", title: "Design review", start: now.addingTimeInterval(9 * 60), end: now.addingTimeInterval(54 * 60),
                          isAllDay: false, color: .systemOrange, link: URL(string: "https://meet.google.com/demo")),
            CalendarEvent(id: "d2", title: "Lunch with Sara", start: now.addingTimeInterval(3 * 3600), end: now.addingTimeInterval(4 * 3600),
                          isAllDay: false, color: .systemGreen, link: nil),
            CalendarEvent(id: "d3", title: "Ship Halo 1.0", start: now.addingTimeInterval(26 * 3600), end: now.addingTimeInterval(27 * 3600),
                          isAllDay: false, color: .systemPurple, link: nil),
        ]
    }

    private static func meetingLink(_ event: EKEvent) -> URL? {
        let pattern = #"https?://[^\s<>"]*(zoom\.us|meet\.google\.com|teams\.microsoft\.com|teams\.live\.com|webex\.com|whereby\.com|facetime\.apple\.com|meet\.jit\.si)[^\s<>"]*"#
        let texts = [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }
        for text in texts {
            if let range = text.range(of: pattern, options: .regularExpression) {
                return URL(string: String(text[range]))
            }
        }
        return nil
    }
}
