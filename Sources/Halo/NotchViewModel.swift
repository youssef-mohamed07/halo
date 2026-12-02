import Combine
import SwiftUI

enum NotchTab: String, CaseIterable, Identifiable {
    case home, system, controls, capture, calendar, shelf, clipboard, timer, notes

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "play.circle.fill"
        case .system: return "cpu.fill"
        case .controls: return "switch.2"
        case .capture: return "camera.viewfinder"
        case .calendar: return "sun.horizon.fill"
        case .shelf: return "tray.full.fill"
        case .clipboard: return "list.clipboard.fill"
        case .timer: return "timer"
        case .notes: return "note.text"
        }
    }

    var title: String {
        switch self {
        case .home: return "Now Playing"
        case .system: return "System"
        case .controls: return "Controls"
        case .capture: return "Capture"
        case .calendar: return "Today"
        case .shelf: return "Shelf"
        case .clipboard: return "Clipboard"
        case .timer: return "Focus"
        case .notes: return "Notes"
        }
    }

    /// Three saturated colors per tab; the first is the accent.
    var colors: [Color] {
        func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
        switch self {
        case .home: return [c(1, 0.25, 0.5), c(0.55, 0.25, 1), c(1, 0.55, 0.2)]
        case .system: return [c(0.1, 0.8, 1), c(0.2, 0.35, 1), c(0.2, 1, 0.7)]
        case .controls: return [c(0.45, 0.35, 1), c(0.1, 0.6, 1), c(0.9, 0.3, 0.9)]
        case .capture: return [c(1, 0.25, 0.35), c(0.85, 0.25, 0.8), c(1, 0.5, 0.2)]
        case .calendar: return [c(1, 0.3, 0.32), c(1, 0.6, 0.2), c(1, 0.3, 0.65)]
        case .shelf: return [c(0.2, 0.5, 1), c(0.1, 0.85, 0.85), c(0.5, 0.3, 1)]
        case .clipboard: return [c(0.1, 0.85, 0.7), c(0.3, 0.9, 0.4), c(0.2, 0.5, 1)]
        case .timer: return [c(1, 0.5, 0.15), c(1, 0.3, 0.5), c(1, 0.8, 0.2)]
        case .notes: return [c(1, 0.8, 0.2), c(1, 0.55, 0.2), c(0.6, 0.9, 0.3)]
        }
    }

    var accent: Color { colors[0] }

    /// 9 colors for a 3×3 mesh.
    var palette: [Color] {
        let a = colors[0], b = colors[1], c = colors[2]
        return [a, b, c, b, c, a, c, a, b]
    }
}

enum NotchStyle: String, CaseIterable {
    case aurora, glass, midnight
    var label: String {
        switch self {
        case .aurora: return "Aurora"
        case .glass: return "Liquid Glass"
        case .midnight: return "Midnight"
        }
    }
}

/// How big the open notch and its cards are. Everything shrinks together, so layouts stay the same.
enum PanelSize: String, CaseIterable {
    case small, medium, large

    var label: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    var scale: CGFloat {
        switch self {
        case .small: return 0.8
        case .medium: return 0.9
        case .large: return 1
        }
    }
}

/// What the closed notch shows on its "ears".
enum LiveActivity: Equatable {
    case none, charging, timer, music, recording, hud, notice, call
}

/// Volume / brightness level shown in the closed notch for a moment.
struct HUDState: Equatable {
    enum Kind { case volume, brightness }
    let kind: Kind
    let value: Double
    let muted: Bool

    var symbol: String {
        switch kind {
        case .brightness: return value < 0.35 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if muted || value < 0.01 { return "speaker.slash.fill" }
            if value < 0.34 { return "speaker.wave.1.fill" }
            if value < 0.67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        }
    }

    var colors: [Color] {
        kind == .volume ? [Color(red: 1, green: 0.35, blue: 0.6), Color(red: 0.6, green: 0.35, blue: 1)]
                        : [Color(red: 1, green: 0.8, blue: 0.2), Color(red: 1, green: 0.5, blue: 0.2)]
    }
}

/// A new badge on an app in the Dock: the notch glows in that app's color.
struct Notice: Equatable {
    let id = UUID()
    let appName: String
    let icon: NSImage?
    let color: Color
    let count: Int
    static func == (a: Notice, b: Notice) -> Bool { a.id == b.id }
}

/// A card that drops out of the notch on its own (AirPods, meeting, prayer, color picker).
struct NotchBanner: Identifiable, Equatable {
    enum Kind {
        case device(name: String, symbol: String, levels: BluetoothBattery.Levels?)
        case meeting(CalendarEvent)
        case prayer(Prayer)
        case colorLive
        case colorPicked
    }

    var id = UUID()
    let kind: Kind
    /// Laid out at this size, then shown at `size` (the panel size setting).
    let designSize: CGSize
    let scale: CGFloat
    var size: CGSize { CGSize(width: designSize.width * scale, height: designSize.height * scale) }

    static func == (a: NotchBanner, b: NotchBanner) -> Bool { a.id == b.id }

    var palette: [Color] {
        func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
        let three: [Color]
        switch kind {
        case .device: three = [c(0.2, 0.55, 1), c(0.6, 0.85, 1), c(0.45, 0.35, 1)]
        case .meeting: three = NotchTab.calendar.colors
        case .prayer: three = [c(0.1, 0.75, 0.55), c(0.95, 0.75, 0.3), c(0.2, 0.5, 0.9)]
        case .colorLive, .colorPicked: three = [c(1, 0.3, 0.5), c(0.3, 0.6, 1), c(1, 0.8, 0.2)]
        }
        return [three[0], three[1], three[2], three[1], three[2], three[0], three[2], three[0], three[1]]
    }
}

@MainActor
final class NotchViewModel: ObservableObject {
    static let closedTopRadius: CGFloat = 6
    static let openTopRadius: CGFloat = 14

    @Published var isOpen = false
    @Published var tab: NotchTab = .home
    @Published var isDropTargeted = false
    /// Notch size of the active screen: the one that opens and shows banners.
    @Published var notchSize: CGSize
    /// The display that opens and shows banners. Every other display shows the closed notch.
    @Published var activeDisplay: CGDirectDisplayID = 0
    @Published var style: NotchStyle {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: "halo.style") }
    }
    @Published var panelSize: PanelSize {
        didSet { UserDefaults.standard.set(panelSize.rawValue, forKey: "halo.size") }
    }
    @Published private(set) var banner: NotchBanner?
    @Published private(set) var hud: HUDState?
    @Published private(set) var notice: Notice?

    // Settings
    @Published var hudEnabled: Bool { didSet { UserDefaults.standard.set(hudEnabled, forKey: "halo.hud") } }
    @Published var glowEnabled: Bool {
        didSet {
            UserDefaults.standard.set(glowEnabled, forKey: "halo.glow")
            badges.isEnabled = glowEnabled
        }
    }
    @Published var meetingAlerts: Bool { didSet { UserDefaults.standard.set(meetingAlerts, forKey: "halo.meetings") } }
    @Published var deviceBanners: Bool { didSet { UserDefaults.standard.set(deviceBanners, forKey: "halo.devices") } }
    @Published var callActivity: Bool {
        didSet {
            UserDefaults.standard.set(callActivity, forKey: "halo.calls")
            calls.isEnabled = callActivity
        }
    }

    /// The open notch is laid out at this size, then shrunk to `openSize`.
    static let designOpenSize = CGSize(width: 800, height: 272)
    var scale: CGFloat { panelSize.scale }
    var openSize: CGSize {
        CGSize(width: Self.designOpenSize.width * scale, height: Self.designOpenSize.height * scale)
    }
    /// The hardware notch in the open panel's own (unshrunk) points, so content clears it exactly.
    var designNotch: CGSize { CGSize(width: notchSize.width / scale, height: notchSize.height / scale) }

    let media = MediaController()
    let calendar = CalendarStore()
    let battery = BatteryMonitor()
    let clipboard = ClipboardStore()
    let shelf = ShelfStore()
    let timer = FocusTimer()
    let system = SystemMonitor()
    let controls = QuickControls()
    let capture = CaptureManager()
    let audio = AudioDevices()
    let meter = MicMeter()
    let weather = WeatherService()
    let prayers = PrayerStore()
    let colorPicker = ColorPicker()
    let badges = BadgeWatcher()
    let hudMonitor = HUDMonitor()
    let calls = CallMonitor()

    /// Set by the controller while the mouse is over a banner, so it stays.
    var bannerHovered = false
    /// Called before a new banner is sized, so the controller can move it to the screen the user is on.
    var willShowBanner: (() -> Void)?
    private var bannerWork: DispatchWorkItem?
    private var hudWork: DispatchWorkItem?
    private var noticeWork: DispatchWorkItem?
    private var bag = Set<AnyCancellable>()

    init(notchSize: CGSize) {
        self.notchSize = notchSize
        let d = UserDefaults.standard
        style = NotchStyle(rawValue: d.string(forKey: "halo.style") ?? "") ?? .aurora
        panelSize = PanelSize(rawValue: d.string(forKey: "halo.size") ?? "") ?? .small
        hudEnabled = d.object(forKey: "halo.hud") as? Bool ?? true
        glowEnabled = d.bool(forKey: "halo.glow")
        meetingAlerts = d.object(forKey: "halo.meetings") as? Bool ?? true
        deviceBanners = d.object(forKey: "halo.devices") as? Bool ?? true
        callActivity = d.object(forKey: "halo.calls") as? Bool ?? true

        // The closed notch and the background depend on these, so re-render when they change.
        let forward: (()) -> Void = { [weak self] _ in self?.objectWillChange.send() }
        media.objectWillChange.sink(receiveValue: forward).store(in: &bag)
        battery.objectWillChange.sink(receiveValue: forward).store(in: &bag)
        timer.objectWillChange.sink(receiveValue: forward).store(in: &bag)
        capture.objectWillChange.sink(receiveValue: forward).store(in: &bag)
        colorPicker.objectWillChange.sink(receiveValue: forward).store(in: &bag)
        calls.objectWillChange.sink(receiveValue: forward).store(in: &bag)
        calls.isEnabled = callActivity
        calls.isOwnMeterRunning = { [weak meter] in meter?.isRunning ?? false }

        badges.isEnabled = glowEnabled
        if let place = weather.place {
            prayers.update(lat: place.lat, lon: place.lon, country: place.country, name: place.name)
        }
        weather.onPlaceChange = { [weak self] place in
            self?.prayers.update(lat: place.lat, lon: place.lon, country: place.country, name: place.name)
        }
        audio.onDefaultInputChange = { [weak self] in self?.meter.restartIfRunning() }
    }

    var activity: LiveActivity {
        if capture.isBusy { return .recording }
        if hud != nil { return .hud }
        if notice != nil { return .notice }
        if calls.call != nil { return .call }
        if battery.showChargingBadge { return .charging }
        if timer.isActive { return .timer }
        if media.isPlaying && media.hasTrack { return .music }
        return .none
    }

    /// Open, or showing a banner: either way the notch is big.
    var isExpanded: Bool { isOpen || banner != nil }

    /// Aurora colors: the album cover on Now Playing, the tab's own colors elsewhere.
    var auroraPalette: [Color] {
        if !isOpen, let banner { return banner.palette }
        if tab == .home, media.palette.count == 9 { return media.palette }
        return tab.palette
    }

    /// Soft colored glow under the closed notch.
    var glowColor: Color? { isExpanded ? nil : closedGlowColor }
    /// The glow a closed notch shows, whether or not another display has the notch open.
    var closedGlowColor: Color? {
        switch activity {
        case .music: return media.accent
        case .notice: return notice?.color
        case .recording: return .red
        case .call: return .green
        default: return nil
        }
    }

    var earWidth: CGFloat { earWidth(notch: notchSize) }
    func earWidth(notch: CGSize) -> CGFloat {
        switch activity {
        case .none: return 0
        case .hud: return 104
        default: return max(notch.height + 18, 52)
        }
    }

    var collapsedSize: CGSize { collapsedSize(notch: notchSize) }
    func collapsedSize(notch: CGSize) -> CGSize {
        CGSize(width: notch.width + earWidth(notch: notch) * 2, height: notch.height)
    }
    var currentSize: CGSize {
        if isOpen { return openSize }
        if let banner { return banner.size }
        return collapsedSize
    }
    var topRadius: CGFloat { isExpanded ? Self.openTopRadius : Self.closedTopRadius }
    var bottomRadius: CGFloat { isExpanded ? 34 * scale : 11 }

    // MARK: Banners

    func showBanner(_ kind: NotchBanner.Kind, duration: TimeInterval?) {
        if !isOpen && banner == nil { willShowBanner?() }
        let new = NotchBanner(kind: kind, designSize: bannerSize(for: kind), scale: scale)
        banner = new
        bannerWork?.cancel()
        if let duration { scheduleBannerDismiss(new.id, after: duration) }
    }

    /// Swaps the content of the banner on screen (e.g. AirPods battery arrived) without restarting it.
    func updateBanner(_ id: UUID, kind: NotchBanner.Kind) {
        guard let current = banner, current.id == id else { return }
        banner = NotchBanner(id: id, kind: kind, designSize: current.designSize, scale: current.scale)
    }

    func dismissBanner() {
        bannerWork?.cancel()
        banner = nil
        bannerHovered = false
    }

    private func scheduleBannerDismiss(_ id: UUID, after seconds: TimeInterval) {
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.banner?.id == id else { return }
                if self.bannerHovered {
                    self.scheduleBannerDismiss(id, after: 1.5)
                } else {
                    self.banner = nil
                }
            }
        }
        bannerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func bannerSize(for kind: NotchBanner.Kind) -> CGSize {
        let h = designNotch.height
        switch kind {
        case .device: return CGSize(width: 460, height: h + 92)
        case .meeting: return CGSize(width: 520, height: h + 100)
        case .prayer: return CGSize(width: 440, height: h + 84)
        case .colorLive: return CGSize(width: 460, height: h + 104)
        case .colorPicked: return CGSize(width: 520, height: h + 120)
        }
    }

    // MARK: HUD and notices

    func showHUD(_ kind: HUDState.Kind, value: Double, muted: Bool) {
        guard hudEnabled, !isExpanded else { return }
        hud = HUDState(kind: kind, value: value, muted: muted)
        hudWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.hud = nil } }
        hudWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    func showNotice(appName: String, appURL: URL?, count: Int) {
        let icon = appURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
        let color = icon?.averageColor.map { Color(nsColor: $0.saturated) } ?? .blue
        notice = Notice(appName: appName, icon: icon, color: color, count: count)
        noticeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.notice = nil } }
        noticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }
}
