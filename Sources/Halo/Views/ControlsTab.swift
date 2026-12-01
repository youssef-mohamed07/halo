import SwiftUI

struct ControlsTab: View {
    @ObservedObject var controls: QuickControls
    @ObservedObject var audio: AudioDevices
    @ObservedObject var meter: MicMeter
    @ObservedObject var picker: ColorPicker

    private let columns = Array(repeating: GridItem(.fixed(132), spacing: 9), count: 3)

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            LazyVGrid(columns: columns, spacing: 9) {
                ToggleTile(title: "Wi-Fi", symbol: "wifi", isOn: controls.wifiOn ?? false,
                           colors: [Color(red: 0.1, green: 0.55, blue: 1), Color(red: 0.2, green: 0.85, blue: 1)],
                           available: controls.wifiOn != nil) { controls.toggleWiFi() }
                ToggleTile(title: "Bluetooth", symbol: "dot.radiowaves.left.and.right", isOn: controls.bluetoothOn ?? false,
                           colors: [Color(red: 0.25, green: 0.4, blue: 1), Color(red: 0.55, green: 0.35, blue: 1)],
                           available: controls.bluetoothOn != nil) { controls.toggleBluetooth() }
                ToggleTile(title: "Dark Mode", symbol: "moon.fill", isOn: controls.darkMode,
                           colors: [Color(red: 0.45, green: 0.3, blue: 1), Color(red: 0.85, green: 0.3, blue: 0.9)]) { controls.toggleDarkMode() }
                ToggleTile(title: "Keep Awake", symbol: "cup.and.heat.waves.fill", isOn: controls.keepAwake,
                           colors: [Color(red: 1, green: 0.55, blue: 0.15), Color(red: 1, green: 0.3, blue: 0.45)]) { controls.toggleKeepAwake() }
                ToggleTile(title: "Desktop Icons", symbol: "menubar.dock.rectangle", isOn: controls.desktopIconsShown,
                           colors: [Color(red: 0.15, green: 0.85, blue: 0.6), Color(red: 0.1, green: 0.65, blue: 0.95)]) { controls.toggleDesktopIcons() }
                ToggleTile(title: "Hidden Files", symbol: "eye.fill", isOn: controls.hiddenFilesShown,
                           colors: [Color(red: 1, green: 0.8, blue: 0.2), Color(red: 1, green: 0.5, blue: 0.2)]) { controls.toggleHiddenFiles() }
                ToggleTile(title: "Hide Dock", symbol: "dock.arrow.down.rectangle", isOn: controls.dockHidden,
                           colors: [Color(red: 0.2, green: 0.75, blue: 1), Color(red: 0.4, green: 0.4, blue: 1)]) { controls.toggleDock() }
                ToggleTile(title: "Hide Menu Bar", symbol: "menubar.arrow.up.rectangle", isOn: controls.menuBarHidden,
                           colors: [Color(red: 0.6, green: 0.4, blue: 1), Color(red: 0.3, green: 0.6, blue: 1)]) { controls.toggleMenuBar() }
                ToggleTile(title: "Mute Mic", symbol: controls.micMuted ? "mic.slash.fill" : "mic.fill", isOn: controls.micMuted,
                           colors: [Color(red: 1, green: 0.3, blue: 0.35), Color(red: 1, green: 0.5, blue: 0.3)]) { controls.toggleMic() }
            }
            .frame(width: 414)

            VStack(spacing: 7) {
                ControlSlider(symbol: controls.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                              value: controls.muted ? 0 : controls.volume,
                              colors: [Color(red: 1, green: 0.35, blue: 0.6), Color(red: 0.6, green: 0.35, blue: 1)],
                              onIconTap: { controls.toggleMute() },
                              onChange: { controls.setVolume($0, commit: false) },
                              onCommit: { controls.setVolume($0, commit: true) })
                HStack(spacing: 6) {
                    DeviceMenu(devices: audio.outputs, current: audio.currentOutput, input: false,
                               tint: Color(red: 1, green: 0.35, blue: 0.6)) { audio.select($0, input: false) }
                    DeviceMenu(devices: audio.inputs, current: audio.currentInput, input: true,
                               tint: Color(red: 1, green: 0.45, blue: 0.3)) { audio.select($0, input: true) }
                }
                MicMeterRow(meter: meter)
                if let brightness = controls.brightness {
                    ControlSlider(symbol: "sun.max.fill", value: brightness,
                                  colors: [Color(red: 1, green: 0.75, blue: 0.15), Color(red: 1, green: 0.45, blue: 0.2)],
                                  onIconTap: nil,
                                  onChange: { controls.setBrightness($0, commit: false) },
                                  onCommit: { controls.setBrightness($0, commit: true) })
                }
                HStack(spacing: 8) {
                    ActionButton(title: "Pick Color", symbol: "eyedropper.halffull",
                                 tint: picker.history.first.map { Color(nsColor: $0.vivid) } ?? .pink) { picker.start() }
                        .help("Live picker with magnifier · ⌃⌥C")
                    ActionButton(title: "Lock", symbol: "lock.fill", tint: .orange) { controls.lockScreen() }
                    ActionButton(title: "Activity", symbol: "waveform.path.ecg", tint: .green) { controls.openActivityMonitor() }
                }
            }
            .onAppear { audio.refresh() }
            .onDisappear { meter.stop() }
        }
        .onAppear { controls.refresh() }
    }
}

struct ToggleTile: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let colors: [Color]
    var available = true
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    Circle().fill(isOn ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.white.opacity(0.12)))
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(isOn ? colors[0] : Color.white.opacity(0.8))
                        .symbolBounce(value: isOn)
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(available ? (isOn ? "On" : "Off") : "Unavailable")
                        .font(.system(size: 10, weight: .medium))
                        .opacity(0.7)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(width: 132, height: 56)
            .background {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(isOn
                          ? AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(Color.white.opacity(hover ? 0.13 : 0.08)))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(isOn ? 0.5 : 0.22), .white.opacity(0.03)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            }
            .shadow(color: isOn ? colors[0].opacity(0.55) : .clear, radius: 10, y: 3)
            .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
        .disabled(!available)
        .opacity(available ? 1 : 0.45)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: isOn)
    }
}

/// Control Center–style fat slider.
struct ControlSlider: View {
    let symbol: String
    let value: Double
    let colors: [Color]
    let onIconTap: (() -> Void)?
    let onChange: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var drag: Double?

    var body: some View {
        HStack(spacing: 8) {
            Button { onIconTap?() } label: {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .symbolReplace()
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .shadow(color: colors[0].opacity(0.6), radius: 6)
            }
            .buttonStyle(PressableStyle())
            .disabled(onIconTap == nil)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let v = min(max(drag ?? value, 0), 1)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.1))
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(24, width * v))
                        .shadow(color: colors[0].opacity(0.5), radius: 8)
                    Text("\(Int((v * 100).rounded()))%")
                        .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 10)
                }
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.7))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let x = min(max(0, g.location.x / width), 1)
                        drag = x
                        onChange(x)
                    }
                    .onEnded { g in
                        onCommit(min(max(0, g.location.x / width), 1))
                        drag = nil
                    })
            }
            .frame(height: 34)
        }
    }
}

/// Chip showing the current speaker or mic; click to switch to another one.
struct DeviceMenu: View {
    let devices: [AudioDevice]
    let current: AudioDevice?
    let input: Bool
    let tint: Color
    let onSelect: (AudioDevice) -> Void

    var body: some View {
        Menu {
            Section(input ? "Microphone" : "Sound output") {
                ForEach(devices) { device in
                    Button {
                        onSelect(device)
                    } label: {
                        if device.id == current?.id {
                            Label(device.name, systemImage: "checkmark")
                        } else {
                            Label(device.name, systemImage: device.symbol(input: input))
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: current?.symbol(input: input) ?? (input ? "mic.fill" : "speaker.wave.2.fill"))
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(tint)
                Text(current?.shortName ?? (input ? "No microphone" : "No output"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: 26)
            .background(Capsule().fill(tint.opacity(0.16)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.4), lineWidth: 0.7))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(input ? "Choose microphone" : "Choose speaker")
    }
}

struct ActionButton: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(tint)
                    .shadow(color: tint.opacity(0.7), radius: hover ? 8 : 4)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(tint.opacity(hover ? 0.28 : 0.16)))
                    .overlay(Circle().strokeBorder(tint.opacity(0.45), lineWidth: 0.8))
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
    }
}

/// "Test mic" button with a live LED-style level meter.
struct MicMeterRow: View {
    @ObservedObject var meter: MicMeter
    private let segments = 22

    var body: some View {
        HStack(spacing: 8) {
            Button { meter.toggle() } label: {
                Label(meter.isRunning ? "Stop" : "Test mic", systemImage: meter.isRunning ? "stop.fill" : "waveform")
                    .font(.system(size: 10.5, weight: .bold))
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(meter.isRunning ? Color.red.opacity(0.6) : Color.white.opacity(0.1)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.7))
            }
            .buttonStyle(PressableStyle())
            if meter.denied {
                Text("Microphone access is off in System Settings")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                HStack(spacing: 2) {
                    ForEach(0..<segments, id: \.self) { i in
                        let lit = meter.isRunning && Double(i) / Double(segments) < meter.level
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(lit ? color(for: i) : Color.white.opacity(0.1))
                            .shadow(color: lit ? color(for: i).opacity(0.8) : .clear, radius: 3)
                    }
                }
                .frame(height: 12)
                .animation(.linear(duration: 0.05), value: meter.level)
            }
        }
    }

    private func color(for i: Int) -> Color {
        let f = Double(i) / Double(segments)
        if f > 0.82 { return .red }
        if f > 0.62 { return .yellow }
        return .green
    }
}
