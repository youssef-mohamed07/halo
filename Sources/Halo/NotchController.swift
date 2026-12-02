import AppKit
import Carbon
import Combine
import SwiftUI

enum NotchGeometry {
    /// The built-in screen with a camera housing, or the main screen as a fallback.
    static func notchScreen() -> NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Size of the hardware notch. Screens without one get a virtual notch of menu-bar height.
    static func displayID(of screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static func notchSize(for screen: NSScreen) -> CGSize {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            return CGSize(width: screen.frame.width - left.width - right.width,
                          height: screen.safeAreaInsets.top)
        }
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        return CGSize(width: 200, height: max(24, menuBar))
    }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Allow the window to sit over the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Clicks work on the first try, even though the panel never activates the app.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Halo's window on one display.
@MainActor
final class NotchWindow {
    let displayID: CGDirectDisplayID
    var screen: NSScreen
    var notchSize: CGSize
    let panel: NotchPanel

    init(screen: NSScreen, panel: NotchPanel) {
        self.displayID = NotchGeometry.displayID(of: screen)
        self.screen = screen
        self.notchSize = NotchGeometry.notchSize(for: screen)
        self.panel = panel
    }
}

@MainActor
final class NotchController {
    let vm: NotchViewModel
    /// One window per connected display, all showing the same view model.
    private var windows: [NotchWindow] = []
    private var ticker: Timer?
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var pinned = false
    private var enteredSincePin = false
    private var menuTracking = false
    private var peekID = 0
    private var hotKey: HotKey?
    private var recordKey: HotKey?
    private var colorKey: HotKey?
    private var monitors: [Any] = []
    private var bag = Set<AnyCancellable>()
    private let windowSize = CGSize(width: 940, height: 380)

    init() {
        let screen = NotchGeometry.notchScreen()
        vm = NotchViewModel(notchSize: NotchGeometry.notchSize(for: screen))
        vm.activeDisplay = NotchGeometry.displayID(of: screen)
    }

    /// The window that opens and shows banners.
    private var active: NotchWindow? {
        windows.first { $0.displayID == vm.activeDisplay } ?? windows.first
    }

    func start() {
        syncWindows()

        let ticker = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker

        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncWindows() }
        }
        nc.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuTracking = true }
        }
        nc.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuTracking = false }
        }

        vm.timer.onFinish = { [weak self] in self?.peek(tab: .timer, seconds: 6) }

        // Dev hook: post "app.halo.debug" with a tab name (or "close") to drive the notch from scripts.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("app.halo.debug"), object: nil, queue: .main) { [weak self] note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated {
                guard let self else { return }
                if let tab = NotchTab(rawValue: command) {
                    self.peek(tab: tab, seconds: 30)
                } else if !self.demo(command) {
                    self.vm.dismissBanner()
                    self.close()
                }
            }
        }

        hotKey = HotKey(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey)) { [weak self] in
            self?.toggleFromHotKey()
        }
        recordKey = HotKey(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | optionKey)) { [weak self] in
            self?.vm.capture.toggleRecording()
        }

        // Keep the notch out of screenshots and recordings.
        vm.capture.willCapture = { [weak self] in
            guard let self else { return }
            self.close()
            self.setSharing(.none)
        }
        vm.capture.didCapture = { [weak self] url in
            guard let self else { return }
            self.setSharing(.readOnly)
            guard let url else { return }
            if self.vm.capture.addToShelf { self.vm.shelf.add(url) }
            self.peek(tab: .capture, seconds: 4)
        }

        wireFeatures()

        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, event.keyCode == UInt16(kVK_Escape), self.vm.isOpen else { return event }
            self.close()
            return nil
        }) { monitors.append(m) }

        // A click anywhere outside the notch (or outside a card) closes it right away.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.handleClick(at: NSEvent.mouseLocation) }
        }) { monitors.append(m) }

        // Halo's window is a bit bigger than the notch; clicks on its transparent edges count as outside too.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            guard let self, let window = event.window, self.windows.contains(where: { $0.panel === window }) else { return event }
            return self.handleClick(at: NSEvent.mouseLocation) ? nil : event
        }) { monitors.append(m) }
    }

    /// Closes the notch or dismisses a card when the click lands outside it. Returns true if it did.
    private func handleClick(at point: NSPoint) -> Bool {
        if vm.colorPicker.isPicking { return false }
        if vm.isOpen {
            let visible = topRect(width: vm.openSize.width + 2 * NotchViewModel.openTopRadius, height: vm.openSize.height)
            guard !visible.contains(point) else { return false }
            close()
            return true
        }
        if let banner = vm.banner {
            let visible = topRect(width: banner.size.width + 2 * NotchViewModel.openTopRadius, height: banner.size.height)
            guard !visible.contains(point) else { return false }
            vm.dismissBanner()
            return true
        }
        return false
    }

    /// Connects the services that pop things out of the notch on their own.
    private func wireFeatures() {
        colorKey = HotKey(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(controlKey | optionKey)) { [weak self] in
            self?.vm.colorPicker.start()
        }

        // Banners need clicks; the closed notch must let them through.
        vm.$banner.sink { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.updateMouseEvents() }
            }
        }.store(in: &bag)

        // A new banner shows on the display the user is looking at.
        vm.willShowBanner = { [weak self] in
            guard let self, let window = self.windowUnderMouse() else { return }
            self.activate(window)
        }

        vm.hudMonitor.onChange = { [weak self] kind, value, muted in
            self?.vm.showHUD(kind == .volume ? .volume : .brightness, value: value, muted: muted)
        }

        vm.badges.onBadge = { [weak self] name, url, count in
            self?.vm.showNotice(appName: name, appURL: url, count: count)
        }

        vm.calendar.onUpcoming = { [weak self] event in
            guard let self, self.vm.meetingAlerts, !self.vm.isOpen else { return }
            NSSound(named: "Hero")?.play()
            self.vm.showBanner(.meeting(event), duration: 25)
        }

        vm.prayers.onPrayerTime = { [weak self] prayer in
            guard let self, !self.vm.isOpen else { return }
            NSSound(named: "Glass")?.play()
            self.vm.showBanner(.prayer(prayer), duration: 15)
        }

        vm.audio.onOutputConnected = { [weak self] device in
            guard let self, self.vm.deviceBanners, !self.vm.isOpen else { return }
            let symbol = device.symbol(input: false)
            self.vm.showBanner(.device(name: device.name, symbol: symbol, levels: nil), duration: 6)
            guard let id = self.vm.banner?.id else { return }
            BluetoothBattery.fetch(deviceName: device.name) { [weak self] levels in
                guard let levels else { return }
                self?.vm.updateBanner(id, kind: .device(name: device.name, symbol: symbol, levels: levels))
            }
        }

        vm.colorPicker.onStart = { [weak self] in
            guard let self else { return }
            self.close()
            self.setSharing(.none)
            self.vm.showBanner(.colorLive, duration: nil)
        }
        vm.colorPicker.onFinish = { [weak self] color in
            guard let self else { return }
            self.setSharing(.readOnly)
            if color != nil {
                self.vm.showBanner(.colorPicked, duration: 7)
            } else {
                self.vm.dismissBanner()
            }
        }
    }

    /// Dev-only previews of things that normally happen on their own.
    private func demo(_ command: String) -> Bool {
        switch command {
        case "demo-device":
            vm.showBanner(.device(name: "AirPods Pro", symbol: "airpodspro",
                                  levels: .init(left: 82, right: 76, caseLevel: 45)), duration: 8)
        case "demo-meeting":
            let event = CalendarEvent(id: "demo", title: "Design review with the team", start: Date().addingTimeInterval(4 * 60),
                                      end: Date().addingTimeInterval(34 * 60), isAllDay: false, color: .systemOrange,
                                      link: URL(string: "https://meet.google.com/abc-defg-hij"))
            vm.showBanner(.meeting(event), duration: 10)
        case "demo-prayer":
            vm.showBanner(.prayer(Prayer(name: "Maghrib", arabic: "المغرب", time: Date(), isPrayer: true)), duration: 8)
        case "demo-hud":
            vm.showHUD(.volume, value: 0.62, muted: false)
        case "demo-hud-max":
            vm.showHUD(.volume, value: 1, muted: false)
        case "demo-notice":
            vm.showNotice(appName: "Messages", appURL: URL(fileURLWithPath: "/System/Applications/Messages.app"), count: 3)
        case "pick":
            vm.colorPicker.start()
        case "demo-data":
            vm.media.loadDemo()
            vm.weather.loadDemo()
            vm.prayers.update(lat: 30.0444, lon: 31.2357, country: "EG", name: "Cairo")
            vm.calendar.loadDemo()
            vm.timer.loadDemo()
            vm.colorPicker.loadDemo()
        case "faith-islam": vm.prayers.choose(.islam)
        case "faith-christian": vm.prayers.choose(.christianity)
        case "faith-none": vm.prayers.choose(.none)
        case "faith-reset": vm.prayers.resetChoice()
        case "demo-prayer-christian":
            vm.showBanner(.prayer(Prayer(name: "Vespers", arabic: "الغروب", time: Date(), isPrayer: true, tradition: .christianity)),
                          duration: 8)
        case "demo-color":
            vm.showBanner(.colorPicked, duration: 10)
        case "demo-convert":
            for url in vm.shelf.items where FileConverter.actions(for: url).contains(.halfSize) {
                vm.shelf.convert(url, .image(.jpeg))
                vm.shelf.convert(url, .halfSize)
            }
        default:
            return false
        }
        return true
    }

    /// Clicking a banner opens the tab it belongs to.
    func openFromBanner(_ banner: NotchBanner) {
        let tab: NotchTab?
        switch banner.kind {
        case .meeting, .prayer: tab = .calendar
        case .device: tab = .controls
        case .colorLive, .colorPicked: tab = nil
        }
        guard let tab else { return }
        vm.dismissBanner()
        vm.tab = tab
        open()
    }

    // MARK: Window

    /// Adds a window for each new display, drops windows of unplugged ones, and refits the rest.
    private func syncWindows() {
        let screens = NSScreen.screens
        let ids = Set(screens.map(NotchGeometry.displayID(of:)))

        for window in windows where !ids.contains(window.displayID) {
            window.panel.orderOut(nil)
            window.panel.close()
        }
        windows.removeAll { !ids.contains($0.displayID) }

        for screen in screens {
            let id = NotchGeometry.displayID(of: screen)
            if let window = windows.first(where: { $0.displayID == id }) {
                window.screen = screen
                window.notchSize = NotchGeometry.notchSize(for: screen)
                updateContent(of: window)
                window.panel.setFrame(panelFrame(on: screen), display: true)
            } else {
                windows.append(makeWindow(on: screen))
            }
        }

        // The active display went away: fall back to the notch screen, closed.
        if !windows.contains(where: { $0.displayID == vm.activeDisplay }) {
            close()
            vm.dismissBanner()
            let fallback = NotchGeometry.displayID(of: NotchGeometry.notchScreen())
            if let window = windows.first(where: { $0.displayID == fallback }) ?? windows.first { activate(window) }
        } else if let active {
            vm.notchSize = active.notchSize
        }
        updateMouseEvents()
    }

    private func makeWindow(on screen: NSScreen) -> NotchWindow {
        let p = NotchPanel(contentRect: panelFrame(on: screen),
                           styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered,
                           defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.isMovable = false
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.ignoresMouseEvents = true
        p.sharingType = windows.first?.panel.sharingType ?? .readOnly

        let window = NotchWindow(screen: screen, panel: p)
        updateContent(of: window)
        p.setFrame(panelFrame(on: screen), display: true)
        p.orderFrontRegardless()
        return window
    }

    private func updateContent(of window: NotchWindow) {
        let view = NotchView(vm: vm, displayID: window.displayID, notchSize: window.notchSize,
                             onBannerTap: { [weak self] banner in self?.openFromBanner(banner) })
        if let host = window.panel.contentView as? NotchHostingView<NotchView> {
            host.rootView = view
        } else {
            let host = NotchHostingView(rootView: view)
            host.sizingOptions = []
            window.panel.contentView = host
        }
    }

    private func panelFrame(on screen: NSScreen) -> NSRect {
        let f = screen.frame
        return NSRect(x: f.midX - windowSize.width / 2, y: f.maxY - windowSize.height,
                      width: windowSize.width, height: windowSize.height)
    }

    /// Makes `window` the display that opens and shows banners.
    private func activate(_ window: NotchWindow) {
        guard vm.activeDisplay != window.displayID || vm.notchSize != window.notchSize else { return }
        vm.activeDisplay = window.displayID
        vm.notchSize = window.notchSize
        updateMouseEvents()
    }

    private func windowUnderMouse() -> NotchWindow? {
        let mouse = NSEvent.mouseLocation
        return windows.first { NSMouseInRect(mouse, $0.screen.frame, false) }
    }

    /// Only the active window takes clicks, and only while it is open or showing a banner.
    private func updateMouseEvents() {
        let expanded = vm.isOpen || vm.banner != nil
        for window in windows {
            window.panel.ignoresMouseEvents = !(expanded && window.displayID == vm.activeDisplay)
        }
    }

    private func setSharing(_ type: NSWindow.SharingType) {
        for window in windows { window.panel.sharingType = type }
    }

    /// A rect hanging from the top-center of the screen, extended slightly above the edge.
    private func topRect(width: CGFloat, height: CGFloat, on screen: NSScreen? = nil) -> NSRect {
        guard let f = (screen ?? active?.screen)?.frame else { return .zero }
        return NSRect(x: f.midX - width / 2, y: f.maxY - height, width: width, height: height + 4)
    }

    private func closedRect(of window: NotchWindow) -> NSRect {
        topRect(width: vm.collapsedSize(notch: window.notchSize).width + 2 * NotchViewModel.closedTopRadius + 10,
                height: window.notchSize.height + 4, on: window.screen)
    }

    /// The window whose closed notch is under the mouse, if any.
    private func hoveredWindow() -> NotchWindow? {
        let mouse = NSEvent.mouseLocation
        return windows.first { closedRect(of: $0).contains(mouse) }
    }

    private func bannerRect() -> NSRect? {
        guard let banner = vm.banner else { return nil }
        return topRect(width: banner.size.width + 2 * NotchViewModel.openTopRadius + 16, height: banner.size.height + 12)
    }

    private func openRect() -> NSRect {
        topRect(width: vm.openSize.width + 2 * NotchViewModel.openTopRadius + 16,
                height: vm.openSize.height + 12)
    }

    // MARK: Hover

    private func tick() {
        let mouse = NSEvent.mouseLocation
        // A banner is showing: hovering keeps it, but doesn't open the full notch.
        if !vm.isOpen, let rect = bannerRect() {
            vm.bannerHovered = rect.contains(mouse)
            cancelOpen()
            return
        }
        if vm.isOpen {
            let inside = openRect().contains(mouse)
            if inside { enteredSincePin = true }
            let typing = active?.panel.isKeyWindow ?? false
            if inside || menuTracking || vm.isDropTargeted || typing || (pinned && !enteredSincePin) {
                cancelClose()
            } else {
                scheduleClose()
            }
        } else if let window = hoveredWindow() {
            activate(window)
            scheduleOpen()
        } else {
            cancelOpen()
        }
    }

    private func scheduleOpen() {
        guard openWork == nil else { return }
        let dragging = NSEvent.pressedMouseButtons & 1 != 0
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.openWork = nil
                guard let window = self.hoveredWindow() else { return }
                self.activate(window)
                if NSEvent.pressedMouseButtons & 1 != 0 { self.vm.tab = .shelf }
                self.open()
            }
        }
        openWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (dragging ? 0.05 : 0.12), execute: work)
    }

    private func cancelOpen() {
        openWork?.cancel()
        openWork = nil
    }

    private func scheduleClose() {
        guard closeWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.closeWork = nil
                self?.close()
            }
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func cancelClose() {
        closeWork?.cancel()
        closeWork = nil
    }

    func open() {
        cancelClose()
        guard !vm.isOpen else { return }
        if vm.banner != nil && !vm.colorPicker.isPicking { vm.dismissBanner() }
        if vm.capture.isBusy { vm.tab = .capture }
        vm.isOpen = true
        updateMouseEvents()
    }

    func close() {
        cancelClose()
        cancelOpen()
        pinned = false
        guard vm.isOpen else { return }
        vm.isOpen = false
        updateMouseEvents()
        for window in windows where window.panel.isKeyWindow { window.panel.resignKey() }
    }

    /// Opens for a few seconds without the mouse (timer done, hotkey).
    private func peek(tab: NotchTab, seconds: Double) {
        vm.tab = tab
        if !vm.isOpen, let window = windowUnderMouse() { activate(window) }
        open()
        pinned = true
        enteredSincePin = false
        peekID += 1
        let id = peekID
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.peekID == id, self.pinned, !self.enteredSincePin else { return }
                self.close()
            }
        }
    }

    private func toggleFromHotKey() {
        if vm.isOpen {
            close()
        } else {
            if let window = windowUnderMouse() { activate(window) }
            open()
            pinned = true
            enteredSincePin = false
            active?.panel.makeKey()
        }
    }
}
