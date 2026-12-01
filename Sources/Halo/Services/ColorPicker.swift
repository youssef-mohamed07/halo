import AppKit
import ScreenCaptureKit

/// Eyedropper with a live preview: while you move over the screen the notch shows a magnified
/// view of the pixels under the cursor, the color and its code. Click to pick, Esc to cancel.
@MainActor
final class ColorPicker: ObservableObject {
    enum Format: String, CaseIterable {
        case hex = "HEX", rgb = "RGB", hsl = "HSL", swiftUI = "SwiftUI"
    }

    @Published private(set) var isPicking = false
    @Published private(set) var liveColor: NSColor?
    @Published private(set) var loupe: CGImage?
    @Published private(set) var picked: NSColor?
    @Published private(set) var history: [NSColor] = []
    @Published private(set) var copiedFormat: Format?

    var onStart: (() -> Void)?
    var onFinish: ((NSColor?) -> Void)?

    private var overlays: [PickerOverlay] = []
    private var poller: Timer?
    private var lastPoint: NSPoint?
    private var sampling = false
    private var pendingSample = false

    init() {
        history = (UserDefaults.standard.stringArray(forKey: "halo.colors") ?? []).compactMap(NSColor.init(hex:))
    }

    func start() {
        guard !isPicking else { return }
        // The live loupe needs macOS 15.2 (one-call screen capture) and Screen Recording.
        var canLoupe = false
        if #available(macOS 15.2, *) { canLoupe = CGPreflightScreenCaptureAccess() }
        guard canLoupe else {
            // No permission yet: ask once, and use the system loupe meanwhile (always, before macOS 15.2).
            if #available(macOS 15.2, *) { CGRequestScreenCaptureAccess() }
            NSColorSampler().show { [weak self] color in
                MainActor.assumeIsolated {
                    guard let self, let color else { return }
                    self.finish(with: color)
                }
            }
            return
        }
        isPicking = true
        liveColor = nil
        loupe = nil
        onStart?()

        for screen in NSScreen.screens {
            let overlay = PickerOverlay(screen: screen)
            overlay.onPick = { [weak self] in self?.pick() }
            overlay.onCancel = { [weak self] in self?.cancel() }
            overlay.orderFrontRegardless()
            overlays.append(overlay)
        }
        let under = overlays.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? overlays.first
        NSApp.activateHalo()
        under?.makeKey()
        NSCursor.crosshair.push()

        let t = Timer(timeInterval: 1.0 / 40, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(t, forMode: .common)
        poller = t
        poll()
    }

    func pick() {
        guard isPicking else { return }
        let color = liveColor
        endSession()
        if let color { finish(with: color) } else { onFinish?(nil) }
    }

    func cancel() {
        guard isPicking else { return }
        endSession()
        onFinish?(nil)
    }

    func copy(_ color: NSColor, as format: Format) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(color.string(format), forType: .string)
        copiedFormat = format
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            MainActor.assumeIsolated { if self?.copiedFormat == format { self?.copiedFormat = nil } }
        }
    }

    func reuse(_ color: NSColor) {
        picked = color
        copy(color, as: .hex)
    }

    /// Sample picked color and history for screenshots; not saved.
    func loadDemo() {
        let hexes = ["#FF4F8B", "#8B5CF6", "#22D3EE", "#FBBF24", "#34D399", "#F97316", "#0EA5E9", "#E11D48"]
        history = hexes.compactMap(NSColor.init(hex:))
        picked = history.first
    }

    private func finish(with color: NSColor) {
        picked = color
        history.removeAll { $0.hexString == color.hexString }
        history.insert(color, at: 0)
        if history.count > 12 { history.removeLast(history.count - 12) }
        UserDefaults.standard.set(history.map(\.hexString), forKey: "halo.colors")
        copy(color, as: .hex)
        onFinish?(color)
    }

    private func endSession() {
        poller?.invalidate()
        poller = nil
        NSCursor.pop()
        overlays.forEach { $0.orderOut(nil) }
        overlays.removeAll()
        isPicking = false
        lastPoint = nil
    }

    private func poll() {
        let point = NSEvent.mouseLocation
        guard point != lastPoint else { return }
        lastPoint = point
        sample(at: point)
    }

    private func sample(at point: NSPoint) {
        guard !sampling else {
            pendingSample = true
            return
        }
        sampling = true
        // ScreenCaptureKit wants global coordinates with the origin at the top-left of the main screen.
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let side: CGFloat = 11
        let rect = CGRect(x: floor(point.x) - floor(side / 2), y: floor(mainHeight - point.y) - floor(side / 2),
                          width: side, height: side)
        Task { [weak self] in
            var image: CGImage?
            if #available(macOS 15.2, *) { image = try? await SCScreenshotManager.captureImage(in: rect) }
            guard let self else { return }
            self.sampling = false
            if self.isPicking, let image {
                self.loupe = image
                self.liveColor = Self.centerColor(of: image)
            }
            if self.pendingSample, self.isPicking, let p = self.lastPoint {
                self.pendingSample = false
                self.sample(at: p)
            }
        }
    }

    private static func centerColor(of image: CGImage) -> NSColor? {
        let w = image.width, h = image.height
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        let i = ((h / 2) * w + (w / 2)) * 4
        return NSColor(srgbRed: CGFloat(px[i]) / 255, green: CGFloat(px[i + 1]) / 255, blue: CGFloat(px[i + 2]) / 255, alpha: 1)
    }
}

/// Invisible full-screen window that catches the click (so it doesn't reach the app below) and Esc.
final class PickerOverlay: NSPanel {
    var onPick: (() -> Void)?
    var onCancel: (() -> Void)?

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = NSColor.black.withAlphaComponent(0.002)
        level = .screenSaver
        hasShadow = false
        ignoresMouseEvents = false
        sharingType = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let view = ClickView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.onClick = { [weak self] right in if right { self?.onCancel?() } else { self?.onPick?() } }
        contentView = view
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onCancel?()        // Esc
        case 36, 49: onPick?()      // Return, Space
        default: super.keyDown(with: event)
        }
    }

    private final class ClickView: NSView {
        var onClick: ((Bool) -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onClick?(false) }
        override func rightMouseDown(with event: NSEvent) { onClick?(true) }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    func string(_ format: ColorPicker.Format) -> String {
        guard let c = usingColorSpace(.sRGB) else { return hexString }
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        switch format {
        case .hex:
            return hexString
        case .rgb:
            return "rgb(\(Int((r * 255).rounded())), \(Int((g * 255).rounded())), \(Int((b * 255).rounded())))"
        case .hsl:
            let maxV = max(r, g, b), minV = min(r, g, b)
            let l = (maxV + minV) / 2
            var h: CGFloat = 0, s: CGFloat = 0
            let d = maxV - minV
            if d > 0 {
                s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
                if maxV == r { h = (g - b) / d + (g < b ? 6 : 0) } else if maxV == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
                h /= 6
            }
            return "hsl(\(Int((h * 360).rounded())), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
        case .swiftUI:
            return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", r, g, b)
        }
    }
}
