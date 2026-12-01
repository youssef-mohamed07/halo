import SwiftUI

/// Cards that drop out of the notch on their own.
struct BannerView: View {
    @ObservedObject var vm: NotchViewModel
    let banner: NotchBanner
    let onTap: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: vm.designNotch.height)
            content
                .padding(.horizontal, 22)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    @ViewBuilder private var content: some View {
        switch banner.kind {
        case .device(let name, let symbol, let levels):
            DeviceBanner(name: name, symbol: symbol, levels: levels)
        case .meeting(let event):
            MeetingBanner(event: event, onDismiss: { vm.dismissBanner() })
        case .prayer(let prayer):
            PrayerBanner(prayer: prayer, next: vm.prayers.next)
        case .colorLive:
            ColorLiveBanner(picker: vm.colorPicker)
        case .colorPicked:
            ColorPickedBanner(picker: vm.colorPicker, onDismiss: { vm.dismissBanner() })
        }
    }
}

// MARK: AirPods & headphones

struct DeviceBanner: View {
    let name: String
    let symbol: String
    let levels: BluetoothBattery.Levels?
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(LinearGradient(colors: [.white, Color(red: 0.7, green: 0.85, blue: 1)],
                                                startPoint: .top, endPoint: .bottom))
                .shadow(color: .cyan.opacity(0.7), radius: 12)
                .scaleEffect(appeared ? 1 : 0.6)
                .rotationEffect(.degrees(appeared ? 0 : -12))
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                Label("Connected", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.green)
            }
            Spacer(minLength: 8)
            if let levels {
                HStack(spacing: 10) {
                    if let l = levels.left { BatteryRing(label: "L", value: l) }
                    if let r = levels.right { BatteryRing(label: "R", value: r) }
                    if let c = levels.caseLevel { BatteryRing(label: "Case", value: c) }
                    if levels.left == nil && levels.right == nil, let m = levels.main { BatteryRing(label: "", value: m) }
                }
                .transition(.scale.combined(with: .opacity))
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.55)) { appeared = true }
        }
        .animation(.spring(response: 0.4), value: levels)
    }
}

struct BatteryRing: View {
    let label: String
    let value: Int

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(.white.opacity(0.12), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: CGFloat(value) / 100)
                    .stroke(value <= 20 ? Color.red : Color.green, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: (value <= 20 ? Color.red : Color.green).opacity(0.6), radius: 4)
                Text("\(value)")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
            }
            .frame(width: 36, height: 36)
            if !label.isEmpty {
                Text(label).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

// MARK: Meeting

struct MeetingBanner: View {
    let event: CalendarEvent
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(nsColor: event.color))
                .frame(width: 5)
                .shadow(color: Color(nsColor: event.color), radius: 6)
            VStack(alignment: .leading, spacing: 4) {
                Label("Up next", systemImage: "bell.badge.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.orange)
                    .symbolWiggle()
                Text(event.title)
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                TimelineView(.periodic(from: .now, by: 15)) { _ in
                    Text(event.timeText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            Spacer(minLength: 8)
            if let link = event.link {
                PillButton(title: "Join", symbol: "video.fill", prominent: true, tint: .green) {
                    NSWorkspace.shared.open(link)
                    onDismiss()
                }
            }
            SmallIconButton(symbol: "xmark", action: onDismiss)
        }
    }
}

// MARK: Prayer

struct PrayerBanner: View {
    let prayer: Prayer
    let next: Prayer?

    var body: some View {
        let christian = prayer.tradition == .christianity
        HStack(spacing: 16) {
            Group {
                if christian {
                    Image(systemName: "cross.fill")
                        .foregroundStyle(LinearGradient(colors: [.yellow, .orange], startPoint: .top, endPoint: .bottom))
                } else {
                    Image(systemName: prayer.name == "Fajr" ? "sunrise.fill" : (prayer.name == "Maghrib" ? "sunset.fill" : "moon.stars.fill"))
                        .symbolRenderingMode(.multicolor)
                }
            }
            .font(.system(size: 34))
            .shadow(color: .yellow.opacity(0.5), radius: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(christian ? "Time to pray · \(prayer.name)" : "It's time for \(prayer.name)")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                Text(christian ? "حان وقت صلاة \(prayer.arabic)" : "حان الآن موعد صلاة \(prayer.arabic)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            Spacer(minLength: 8)
            Text(prayer.time.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(LinearGradient(colors: [.white, .yellow], startPoint: .top, endPoint: .bottom))
        }
    }
}

// MARK: Color picker

/// Live view while picking: magnified pixels, the color and its code, updating as the mouse moves.
struct ColorLiveBanner: View {
    @ObservedObject var picker: ColorPicker

    var body: some View {
        HStack(spacing: 16) {
            Loupe(image: picker.loupe)
            let color = picker.liveColor ?? .black
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: color))
                .frame(width: 64, height: 64)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.5), lineWidth: 1.5))
                .shadow(color: Color(nsColor: color).opacity(0.8), radius: 14)
            VStack(alignment: .leading, spacing: 4) {
                Text(color.hexString)
                    .font(.system(size: 22, weight: .heavy, design: .monospaced))
                    .contentTransition(.numericText())
                Text(color.string(.rgb))
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.7))
                Text("Click to pick  ·  Esc to cancel")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer(minLength: 0)
        }
    }
}

struct Loupe: View {
    let image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.none)
                    .aspectRatio(contentMode: .fill)
            } else {
                Color.black
            }
            // Center pixel marker
            Rectangle()
                .strokeBorder(.white, lineWidth: 1.5)
                .frame(width: 10, height: 10)
                .shadow(color: .black, radius: 1)
        }
        .frame(width: 76, height: 76)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 2))
        .shadow(color: .black.opacity(0.5), radius: 8)
    }
}

/// After picking: big swatch, copy in any format, recent colors.
struct ColorPickedBanner: View {
    @ObservedObject var picker: ColorPicker
    let onDismiss: () -> Void

    var body: some View {
        let color = picker.picked ?? .black
        HStack(alignment: .center, spacing: 16) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(nsColor: color))
                .frame(width: 78, height: 78)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.5), lineWidth: 1.5))
                .shadow(color: Color(nsColor: color).opacity(0.9), radius: 16)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(color.hexString)
                        .font(.system(size: 20, weight: .heavy, design: .monospaced))
                    if picker.copiedFormat != nil {
                        Label("Copied", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.green)
                            .transition(.scale.combined(with: .opacity))
                    }
                    Spacer()
                    SmallIconButton(symbol: "eyedropper") { picker.start() }.help("Pick another")
                }
                HStack(spacing: 6) {
                    ForEach(ColorPicker.Format.allCases, id: \.self) { format in
                        OptionChip(title: format.rawValue, symbol: "doc.on.doc", isOn: picker.copiedFormat == format,
                                   tint: Color(nsColor: color.vivid)) {
                            picker.copy(color, as: format)
                        }
                    }
                }
                HStack(spacing: 5) {
                    ForEach(Array(picker.history.prefix(10).enumerated()), id: \.offset) { _, swatch in
                        Circle()
                            .fill(Color(nsColor: swatch))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1))
                            .onTapGesture { picker.reuse(swatch) }
                            .help(swatch.hexString)
                    }
                }
            }
        }
        .animation(.spring(response: 0.3), value: picker.copiedFormat)
    }
}
