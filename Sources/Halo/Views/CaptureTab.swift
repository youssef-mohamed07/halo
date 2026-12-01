import SwiftUI

struct CaptureTab: View {
    @ObservedObject var capture: CaptureManager
    @ObservedObject var audio: AudioDevices

    private let red = Color(red: 1, green: 0.25, blue: 0.35)

    var body: some View {
        HStack(spacing: 12) {
            screenshotCard.frame(width: 286)
            recordCard.frame(width: 252)
            lastCaptureCard
        }
    }

    // MARK: Screenshot

    private var screenshotCard: some View {
        GlassCard(tint: .cyan) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Screenshot", systemImage: "camera.fill")
                        .font(.system(size: 12.5, weight: .bold))
                    Spacer()
                    if let flash = capture.flash {
                        Text(flash)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.green)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                HStack(spacing: 8) {
                    ModeButton(title: "Area", symbol: "rectangle.dashed", colors: [.cyan, .blue]) { capture.screenshot(.area) }
                    ModeButton(title: "Window", symbol: "macwindow", colors: [.purple, .pink]) { capture.screenshot(.window) }
                    ModeButton(title: "Screen", symbol: "display", colors: [.orange, .pink]) { capture.screenshot(.screen) }
                }
                FlowRow {
                    OptionChip(title: "Copy only", symbol: "doc.on.clipboard", isOn: capture.copyToClipboard, tint: .cyan) {
                        capture.copyToClipboard.toggle()
                    }
                    OptionChip(title: capture.delay == 0 ? "No timer" : "\(capture.delay)s timer", symbol: "timer",
                               isOn: capture.delay > 0, tint: .orange) {
                        capture.delay = [0: 3, 3: 5, 5: 10][capture.delay] ?? 0
                    }
                    OptionChip(title: "Shadow", symbol: "shadow", isOn: capture.windowShadow, tint: .purple) {
                        capture.windowShadow.toggle()
                    }
                    OptionChip(title: "To Shelf", symbol: "tray.and.arrow.down.fill", isOn: capture.addToShelf, tint: .blue) {
                        capture.addToShelf.toggle()
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
        }
        .animation(.spring(response: 0.3), value: capture.flash)
    }

    // MARK: Recording

    private var recordCard: some View {
        GlassCard(tint: red) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Screen Recording", systemImage: "record.circle")
                        .font(.system(size: 12.5, weight: .bold))
                    Spacer()
                    Text("⌃⌥R")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                }
                HStack(spacing: 12) {
                    RecordButton(isRecording: capture.isBusy, color: red) { capture.toggleRecording() }
                    VStack(alignment: .leading, spacing: 4) {
                        if let n = capture.countdown {
                            Text("Starting in \(n)…")
                                .font(.system(size: 14, weight: .heavy, design: .rounded))
                                .foregroundStyle(red)
                        } else if capture.isRecording {
                            RecordingClock(start: capture.recordingStart, size: 22)
                            Text("Click to stop and save")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.6))
                        } else {
                            Text("Full screen")
                                .font(.system(size: 13.5, weight: .bold))
                            Button { capture.recordWithSystemToolbar() } label: {
                                Label("Area or window…", systemImage: "rectangle.dashed.badge.record")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                FlowRow {
                    OptionChip(title: "Mic", symbol: capture.recordMic ? "mic.fill" : "mic.slash", isOn: capture.recordMic, tint: red) {
                        capture.recordMic.toggle()
                    }
                    OptionChip(title: "Clicks", symbol: "cursorarrow.click.2", isOn: capture.showClicks, tint: .orange) {
                        capture.showClicks.toggle()
                    }
                    OptionChip(title: "Cursor", symbol: "cursorarrow", isOn: capture.recordCursor, tint: .pink) {
                        capture.recordCursor.toggle()
                    }
                    OptionChip(title: "3·2·1", symbol: "timer", isOn: capture.countdownEnabled, tint: .yellow) {
                        capture.countdownEnabled.toggle()
                    }
                }
                if capture.recordMic, let mic = audio.currentInput {
                    Label(mic.name, systemImage: mic.symbol(input: true))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
        }
        .disabled(false)
    }

    // MARK: Last capture

    private var lastCaptureCard: some View {
        GlassCard(tint: .purple) {
            VStack(spacing: 8) {
                if let url = capture.lastCapture {
                    FileThumbnail(url: url, size: 112)
                        .frame(maxWidth: .infinity, maxHeight: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                        .onDrag { NSItemProvider(object: url as NSURL) }
                        .onTapGesture(count: 2) { capture.open(url) }
                        .help("Drag it anywhere · double-click to open")
                    Text(url.lastPathComponent)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        SmallIconButton(symbol: "arrow.up.forward.app") { capture.open(url) }.help("Open")
                        SmallIconButton(symbol: "folder") { capture.reveal(url) }.help("Show in Finder")
                        SmallIconButton(symbol: "doc.on.doc") { capture.copy(url) }.help("Copy")
                    }
                } else {
                    EmptyState(symbol: "photo.on.rectangle.angled", title: "Last capture",
                               subtitle: "Shows up here. Drag it into any app.")
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct ModeButton: View {
    let title: String
    let symbol: String
    let colors: [Color]
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: colors[0].opacity(0.7), radius: hover ? 8 : 4)
                Text(title).font(.system(size: 11, weight: .bold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(hover ? AnyShapeStyle(LinearGradient(colors: colors.map { $0.opacity(0.3) }, startPoint: .topLeading, endPoint: .bottomTrailing))
                            : AnyShapeStyle(Color.white.opacity(0.07))))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(hover ? 0.35 : 0.12), lineWidth: 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
        .animation(.spring(response: 0.25), value: hover)
    }
}

struct RecordButton: View {
    let isRecording: Bool
    let color: Color
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(.white.opacity(0.85), lineWidth: 3)
                RoundedRectangle(cornerRadius: isRecording ? 5 : 22, style: .continuous)
                    .fill(LinearGradient(colors: [color, color.blend(.orange, 0.3)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: isRecording ? 20 : 42, height: isRecording ? 20 : 42)
            }
            .frame(width: 54, height: 54)
            .shadow(color: color.opacity(hover || isRecording ? 0.9 : 0.5), radius: hover ? 14 : 9)
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
        .animation(.spring(response: 0.35, dampingFraction: 0.65), value: isRecording)
    }
}

struct SmallIconButton: View {
    let symbol: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .frame(width: 30, height: 24)
                .background(Capsule().fill(.white.opacity(hover ? 0.18 : 0.09)))
        }
        .buttonStyle(PressableStyle())
        .onHover { hover = $0 }
    }
}

/// Lays chips out left to right, wrapping to a new line when needed.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
