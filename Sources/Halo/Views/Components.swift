import QuickLookThumbnailing
import SwiftUI

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.98, green: 0.25, blue: 0.4), Color(red: 0.45, green: 0.2, blue: 0.95)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Little equalizer that dances while music plays.
struct AudioBars: View {
    let isPlaying: Bool
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let phase = t * (4.5 + Double(i) * 1.4) + Double(i) * 1.9
                    let height = isPlaying ? 0.3 + 0.7 * abs(sin(phase)) : 0.25
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5)
                        .scaleEffect(x: 1, y: height, anchor: .center)
                }
            }
        }
    }
}

struct ControlButton: View {
    let symbol: String
    var size: CGFloat = 16
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .symbolReplace()
                .frame(width: size + 18, height: size + 14)
                .background(Circle().fill(.white.opacity(hover ? 0.13 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// Drawn by hand: system button styles dim themselves in a panel that never becomes active.
struct PillButton: View {
    let title: String
    let symbol: String
    var prominent = false
    var tint: Color = .orange
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background {
                    Capsule().fill(prominent
                        ? AnyShapeStyle(LinearGradient(colors: [tint, tint.blend(.pink, 0.35)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing))
                        : AnyShapeStyle(Color.white.opacity(hover ? 0.18 : 0.11)))
                }
                .overlay {
                    Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)],
                                                          startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                }
                .shadow(color: prominent ? tint.opacity(hover ? 0.55 : 0.35) : .clear, radius: 10, y: 3)
                .brightness(prominent && hover ? 0.06 : 0)
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Thin glowing track that thickens on hover; drag or click anywhere to set it.
struct GlassSlider: View {
    let value: Double
    let colors: [Color]
    let onChange: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var drag: Double?
    @State private var hover = false

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let v = min(max(drag ?? value, 0), 1)
            let active = hover || drag != nil
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(active ? 8 : 5, width * v))
                    .shadow(color: (colors.first ?? .white).opacity(0.7), radius: active ? 8 : 4)
                Circle()
                    .fill(.white)
                    .frame(width: 13, height: 13)
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                    .scaleEffect(active ? 1 : 0.01)
                    .offset(x: min(max(0, width * v - 6.5), width - 13))
            }
            .frame(height: active ? 8 : 5)
            .frame(maxHeight: .infinity)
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
        .frame(height: 16)
        .onHover { hover = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: hover)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: drag == nil)
    }
}

/// Big round play button filled with the cover's colors.
struct PlayButton: View {
    let isPlaying: Bool
    let colors: [Color]
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.05)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 2)
                    .symbolReplace()
                    .offset(x: isPlaying ? 0 : 1.5)
            }
            .frame(width: 48, height: 48)
            .shadow(color: (colors.first ?? .pink).opacity(hover ? 0.9 : 0.6), radius: hover ? 16 : 10)
            .scaleEffect(hover ? 1.06 : 1)
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: hover)
    }
}

/// Icon button that lights up in its tint when on (shuffle, repeat, favorite).
struct IconToggle: View {
    let symbol: String
    let isOn: Bool
    var tint: Color = .white
    var size: CGFloat = 14
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(isOn ? tint : Color.white.opacity(hover ? 0.9 : 0.55))
                    .shadow(color: isOn ? tint.opacity(0.8) : .clear, radius: 6)
                    .symbolReplace()
                Circle().fill(isOn ? tint : .clear).frame(width: 4, height: 4)
            }
            .frame(width: size + 18, height: size + 18)
            .background(Circle().fill(.white.opacity(hover ? 0.1 : 0)))
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
    }
}

/// Card with a soft border used across the tabs.
struct GlassCard<Content: View>: View {
    var tint: Color = .white
    @ViewBuilder let content: Content

    var body: some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.18), .white.opacity(0.04)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            }
    }
}

struct RecordingDot: View {
    @State private var on = false

    var body: some View {
        Circle()
            .fill(Color.red)
            .frame(width: 9, height: 9)
            .shadow(color: .red, radius: on ? 6 : 1)
            .opacity(on ? 1 : 0.45)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

struct RecordingClock: View {
    let start: Date?
    var size: CGFloat = 12

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let s = Int(context.date.timeIntervalSince(start ?? context.date))
            Text(String(format: "%d:%02d", s / 60, s % 60))
                .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.red)
        }
    }
}

/// How long a call has lasted, in the closed notch.
struct CallClock: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let s = max(0, Int(context.date.timeIntervalSince(since)))
            Text(s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                           : String(format: "%d:%02d", s / 60, s % 60))
                .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.green)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

/// Small on/off chip for options.
struct OptionChip: View {
    let title: String
    let symbol: String
    let isOn: Bool
    var tint: Color = .white
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9.5, weight: .bold))
                Text(title).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 22)
            .foregroundStyle(isOn ? Color.white : Color.white.opacity(0.6))
            .background(Capsule().fill(isOn ? tint.opacity(0.55) : Color.white.opacity(hover ? 0.12 : 0.07)))
            .overlay(Capsule().strokeBorder(isOn ? tint.opacity(0.8) : .white.opacity(0.12), lineWidth: 0.7))
            .shadow(color: isOn ? tint.opacity(0.45) : .clear, radius: 5)
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
        .animation(.spring(response: 0.3), value: isOn)
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Quick Look thumbnail, falling back to the Finder icon.
struct FileThumbnail: View {
    let url: URL
    let size: CGFloat
    @State private var thumbnail: NSImage?

    var body: some View {
        Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .task(id: url) {
                let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size),
                                                           scale: 2, representationTypes: .thumbnail)
                if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                    thumbnail = rep.nsImage
                }
            }
    }
}
