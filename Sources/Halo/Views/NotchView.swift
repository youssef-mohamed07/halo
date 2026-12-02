import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct NotchView: View {
    @ObservedObject var vm: NotchViewModel
    /// The display this window sits on, and the size of its notch (real or virtual).
    var displayID: CGDirectDisplayID
    var notchSize: CGSize
    var onBannerTap: (NotchBanner) -> Void = { _ in }

    var body: some View {
        // Only the active display opens and shows banners; the others keep the closed notch.
        let active = vm.activeDisplay == displayID
        let isOpen = active && vm.isOpen
        let banner = active ? vm.banner : nil
        let expanded = isOpen || banner != nil
        let size = isOpen ? vm.openSize : (banner?.size ?? vm.collapsedSize(notch: notchSize))
        let topRadius = expanded ? NotchViewModel.openTopRadius : NotchViewModel.closedTopRadius
        let shape = NotchShape(topRadius: topRadius, bottomRadius: expanded ? 34 * vm.scale : 11)

        ZStack(alignment: .top) {
            NotchBackground(vm: vm, shape: shape, isExpanded: expanded, notchHeight: notchSize.height)

            if isOpen {
                OpenNotchContent(vm: vm)
                    .frame(width: NotchViewModel.designOpenSize.width, height: NotchViewModel.designOpenSize.height,
                           alignment: .top)
                    .scaleEffect(vm.scale, anchor: .top)
                    .frame(width: vm.openSize.width, height: vm.openSize.height, alignment: .top)
                    .padding(.horizontal, topRadius)
                    .transition(.asymmetric(
                        insertion: .opacity
                            .combined(with: .scale(scale: 0.9, anchor: .top))
                            .animation(.spring(response: 0.42, dampingFraction: 0.8).delay(0.06)),
                        removal: .opacity.animation(.easeOut(duration: 0.1))))
            } else if let banner {
                BannerView(vm: vm, banner: banner, onTap: { onBannerTap(banner) })
                    .frame(width: banner.designSize.width, height: banner.designSize.height, alignment: .top)
                    .scaleEffect(banner.scale, anchor: .top)
                    .frame(width: banner.size.width, height: banner.size.height, alignment: .top)
                    .padding(.horizontal, topRadius)
                    .id(banner.id)
                    .transition(.asymmetric(
                        insertion: .opacity
                            .combined(with: .scale(scale: 0.85, anchor: .top))
                            .animation(.spring(response: 0.45, dampingFraction: 0.75).delay(0.05)),
                        removal: .opacity.animation(.easeOut(duration: 0.12))))
            } else {
                CollapsedNotchContent(vm: vm, notchSize: notchSize)
                    .padding(.horizontal, topRadius)
                    .transition(.opacity.animation(.easeInOut(duration: 0.2)))
            }
        }
        .frame(width: size.width + topRadius * 2, height: size.height, alignment: .top)
        .clipShape(shape)
        .shadow(color: .black.opacity(expanded ? 0.55 : 0), radius: 24, y: 12)
        // Closed: a soft glow in the color of what's going on (song cover, app with a new badge, recording).
        .shadow(color: ((expanded ? nil : vm.closedGlowColor) ?? .clear).opacity(0.8), radius: vm.activity == .notice ? 14 : 9, y: 2)
        .onDrop(of: [UTType.fileURL], isTargeted: $vm.isDropTargeted) { providers in
            vm.shelf.add(providers)
            vm.tab = .shelf
            return true
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.44, dampingFraction: 0.78), value: isOpen)
        .animation(.spring(response: 0.44, dampingFraction: 0.78), value: banner)
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: vm.activity)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: Background

struct NotchBackground: View {
    @ObservedObject var vm: NotchViewModel
    let shape: NotchShape
    let isExpanded: Bool
    let notchHeight: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            if isExpanded && vm.style != .midnight {
                if vm.style == .aurora {
                    // Saturated color under the glass, plus a dark base so it never washes out.
                    Color.black.opacity(0.55)
                    AuroraView(colors: vm.auroraPalette)
                        .opacity(0.85)
                        .animation(.easeInOut(duration: 0.8), value: vm.tab)
                }
                Rectangle()
                    .fill(.clear)
                    .haloGlass(tint: .black.opacity(vm.style == .aurora ? 0.28 : 0.55), in: shape)
                // A second dark layer keeps text readable over white windows.
                shape.fill(LinearGradient(colors: [.black.opacity(0.35), .black.opacity(vm.style == .aurora ? 0.05 : 0.15)],
                                          startPoint: .top, endPoint: .bottom))
                // Fade to black at the top so the panel grows out of the hardware notch.
                LinearGradient(colors: [.black, .black.opacity(0.85), .black.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: notchHeight + 26)
                // Light catching the glass edge.
                shape.stroke(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.08), .white.opacity(0.3)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 1.2)
            } else {
                Color.black
            }
            if isExpanded && vm.isDropTargeted {
                shape.fill(Color.accentColor.opacity(0.22))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: Closed state

struct CollapsedNotchContent: View {
    @ObservedObject var vm: NotchViewModel
    let notchSize: CGSize

    var body: some View {
        let ear = vm.earWidth(notch: notchSize)
        HStack(spacing: 0) {
            leading.frame(width: ear)
            Color.clear.frame(width: notchSize.width)
            trailing.frame(width: ear)
        }
        .frame(height: notchSize.height)
    }

    @ViewBuilder private var leading: some View {
        switch vm.activity {
        case .music:
            ArtworkView(image: vm.media.artwork, size: 20, radius: 5)
        case .timer:
            Image(systemName: vm.timer.state == .paused ? "pause.fill" : "timer")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.orange)
        case .charging:
            Image(systemName: "bolt.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.green)
                .symbolPulse()
        case .recording:
            RecordingDot()
        case .call:
            if let call = vm.calls.call {
                ZStack(alignment: .bottomTrailing) {
                    if let icon = call.icon {
                        Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                    } else {
                        Image(systemName: "mic.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.green)
                    }
                    Circle().fill(.green).frame(width: 7, height: 7)
                        .overlay(Circle().stroke(.black, lineWidth: 1.5))
                        .offset(x: 2, y: 2)
                }
                .help("\(call.name) is using the microphone")
            }
        case .hud:
            if let hud = vm.hud {
                Image(systemName: hud.symbol)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .symbolReplace()
            }
        case .notice:
            if let notice = vm.notice {
                Group {
                    if let icon = notice.icon {
                        Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                    } else {
                        Image(systemName: "bell.fill").foregroundStyle(notice.color)
                    }
                }
                .symbolBounce(value: notice.id)
            }
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder private var trailing: some View {
        switch vm.activity {
        case .music:
            AudioBars(isPlaying: vm.media.isPlaying, color: vm.media.accent)
                .frame(width: 18, height: 12)
        case .timer:
            Text(FocusTimer.format(vm.timer.remaining))
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.orange)
                .contentTransition(.numericText(countsDown: true))
        case .charging:
            Text("\(vm.battery.level)%")
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.green)
        case .call:
            if let call = vm.calls.call {
                CallClock(since: call.since)
            }
        case .recording:
            if let n = vm.capture.countdown {
                Text("\(n)")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(.red)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: n)
            } else {
                RecordingClock(start: vm.capture.recordingStart)
            }
        case .hud:
            if let hud = vm.hud {
                HStack(spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.18))
                            Capsule()
                                .fill(LinearGradient(colors: hud.colors, startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(5, geo.size.width * (hud.muted ? 0 : hud.value)))
                                .shadow(color: hud.colors[0].opacity(0.8), radius: 4)
                        }
                    }
                    .frame(width: 58, height: 5)
                    Text("\(Int(((hud.muted ? 0 : hud.value) * 100).rounded()))")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: 26, alignment: .trailing)
                        .contentTransition(.numericText())
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.85), value: hud.value)
            }
        case .notice:
            if let notice = vm.notice {
                Text("\(notice.count)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 18)
                    .background(Capsule().fill(Color.red))
                    .shadow(color: notice.color, radius: 6)
            }
        case .none:
            EmptyView()
        }
    }
}

// MARK: Open state

struct OpenNotchContent: View {
    @ObservedObject var vm: NotchViewModel
    @Namespace private var tabNamespace

    var body: some View {
        let notch = vm.designNotch
        let side = (NotchViewModel.designOpenSize.width - notch.width) / 2
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 1) {
                    ForEach(NotchTab.allCases) { tab in
                        TabButton(tab: tab, selected: $vm.tab, namespace: tabNamespace)
                    }
                }
                .padding(.leading, 14)
                .frame(width: side, alignment: .leading)

                Color.clear.frame(width: notch.width)

                HStack(spacing: 12) {
                    BatteryBadge(battery: vm.battery)
                    SettingsMenu(vm: vm)
                }
                .padding(.trailing, 16)
                .frame(width: side, alignment: .trailing)
            }
            .frame(height: notch.height)

            Group {
                switch vm.tab {
                case .home: HomeTab(media: vm.media)
                case .system: SystemTab(sys: vm.system, battery: vm.battery)
                case .controls: ControlsTab(controls: vm.controls, audio: vm.audio, meter: vm.meter, picker: vm.colorPicker)
                case .capture: CaptureTab(capture: vm.capture, audio: vm.audio)
                case .calendar: TodayTab(calendar: vm.calendar, weather: vm.weather, prayers: vm.prayers)
                case .shelf: ShelfTab(shelf: vm.shelf, isTargeted: vm.isDropTargeted)
                case .clipboard: ClipboardTab(store: vm.clipboard)
                case .timer: TimerTab(timer: vm.timer)
                case .notes: NotesTab()
                }
            }
            .id(vm.tab)
            .blurReplaceTransition()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 22)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .animation(.smooth(duration: 0.28), value: vm.tab)
    }
}

struct TabButton: View {
    let tab: NotchTab
    @Binding var selected: NotchTab
    let namespace: Namespace.ID
    @State private var hover = false

    var body: some View {
        Button {
            selected = tab
        } label: {
            ZStack {
                if selected == tab {
                    Capsule()
                        .fill(LinearGradient(colors: [tab.colors[0], tab.colors[1]], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.7))
                        .shadow(color: tab.accent.opacity(0.7), radius: 7)
                        .matchedGeometryEffect(id: "tab", in: namespace)
                } else if hover {
                    Capsule().fill(.white.opacity(0.1))
                }
                Image(systemName: tab.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected == tab ? Color.white : (hover ? tab.accent : Color.white.opacity(0.55)))
            }
            .frame(width: 28, height: 22)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(tab.title)
    }
}

struct BatteryBadge: View {
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        if battery.hasBattery {
            HStack(spacing: 5) {
                Text("\(battery.level)%")
                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.75))
                Image(systemName: battery.symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(battery.tint)
            }
        }
    }
}

struct SettingsMenu: View {
    @ObservedObject var vm: NotchViewModel
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Menu {
            Picker("Style", selection: $vm.style) {
                ForEach(NotchStyle.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Size", selection: $vm.panelSize) {
                ForEach(PanelSize.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Divider()
            Toggle("Volume & Brightness HUD", isOn: $vm.hudEnabled)
            Toggle("Glow on New Notifications", isOn: $vm.glowEnabled)
            Toggle("Meeting Alerts", isOn: $vm.meetingAlerts)
            Toggle("AirPods & Headphones Card", isOn: $vm.deviceBanners)
            Toggle("Calls & Microphone in Use", isOn: $vm.callActivity)
            Menu("Faith & Prayers") {
                FaithSettings(prayers: vm.prayers)
            }
            Divider()
            Toggle("Launch at Login", isOn: Binding(
                get: { launchAtLogin },
                set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        launchAtLogin = on
                    } catch {
                        NSSound.beep()
                    }
                }))
            Text("⌃⌥Space  open  ·  ⌃⌥R  record  ·  ⌃⌥C  pick color")
            Divider()
            Button("Quit Halo") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct FaithSettings: View {
    @ObservedObject var prayers: PrayerStore

    static func minutes(_ n: Int) -> String { n == 0 ? "on time" : "\(n > 0 ? "+" : "−")\(abs(n)) min" }

    var body: some View {
        Picker("Show", selection: Binding(get: { prayers.faith }, set: { prayers.choose($0) })) {
            ForEach(Faith.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.inline)
        if prayers.faith != .none {
            Divider()
            Toggle("Alert at Prayer Time", isOn: $prayers.alertsEnabled)
        }
        if prayers.faith == .islam {
            Picker("Calculation Method", selection: Binding(
                get: { prayers.automaticMethod ? nil : prayers.method },
                set: { choice in
                    if let choice {
                        prayers.method = choice
                        prayers.automaticMethod = false
                    } else {
                        prayers.automaticMethod = true
                    }
                })) {
                Text("Automatic · \(prayers.recommendedMethod.label)").tag(PrayerMethod?.none)
                Divider()
                ForEach(PrayerMethod.allCases) { Text($0.label).tag(PrayerMethod?.some($0)) }
            }
            Toggle("Hanafi Asr", isOn: $prayers.hanafi)
            Menu("Adjust Minutes") {
                ForEach(PrayerStore.adjustable, id: \.self) { name in
                    Picker("\(name)  \(Self.minutes(prayers.offset(for: name)))", selection: Binding(
                        get: { prayers.offset(for: name) },
                        set: { prayers.setOffset($0, for: name) })) {
                        ForEach(Array(-10...10), id: \.self) { Text(Self.minutes($0)).tag($0) }
                    }
                }
                Divider()
                Button("Reset All") { prayers.offsets = [:] }
            }
            Picker("Hijri Date", selection: $prayers.hijriOffset) {
                ForEach(Array(-2...2), id: \.self) { n in
                    Text(n == 0 ? "Umm al-Qura" : "\(n > 0 ? "+" : "−")\(abs(n)) day\(abs(n) == 1 ? "" : "s")").tag(n)
                }
            }
        }
        if prayers.faith == .christianity {
            Toggle("Verse of the Day in Arabic", isOn: $prayers.verseInArabic)
        }
    }
}
