import AppKit
import SwiftUI

// Halo runs from macOS 13 Ventura up. Newer looks and animations are used where the system
// has them, with a close fallback before that.

extension View {
    /// Symbol swaps animate on macOS 14 and later.
    @ViewBuilder func symbolReplace() -> some View {
        if #available(macOS 14, *) { contentTransition(.symbolEffect(.replace)) } else { self }
    }

    @ViewBuilder func symbolBounce<V: Equatable>(value: V) -> some View {
        if #available(macOS 14, *) { symbolEffect(.bounce, value: value) } else { self }
    }

    @ViewBuilder func symbolPulse() -> some View {
        if #available(macOS 14, *) { symbolEffect(.pulse) } else { self }
    }

    /// A short wiggle to catch the eye (a pulse on macOS 14).
    @ViewBuilder func symbolWiggle() -> some View {
        if #available(macOS 15, *) {
            symbolEffect(.wiggle, options: .repeat(2))
        } else if #available(macOS 14, *) {
            symbolEffect(.pulse, options: .repeat(2))
        } else {
            self
        }
    }

    /// Tab changes blur into each other on macOS 14 and later, fade before.
    @ViewBuilder func blurReplaceTransition() -> some View {
        if #available(macOS 14, *) { transition(.blurReplace) } else { transition(.opacity) }
    }

    /// Liquid Glass on macOS 26 and later; frosted glass of the desktop behind it before.
    @ViewBuilder func haloGlass<S: Shape>(tint: Color, in shape: S) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.tint(tint), in: shape)
        } else {
            background(VisualEffectBlur().clipShape(shape))
                .overlay(shape.fill(tint))
        }
    }
}

/// The system's behind-window blur, for macOS versions without Liquid Glass.
struct VisualEffectBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

extension Color {
    /// This color blended toward another (Color.mix on macOS 15 and later).
    func blend(_ other: Color, _ amount: Double) -> Color {
        if #available(macOS 15, *) { return mix(with: other, by: amount) }
        guard let a = NSColor(self).usingColorSpace(.sRGB),
              let mixed = a.blended(withFraction: amount, of: NSColor(other).usingColorSpace(.sRGB) ?? NSColor(other))
        else { return self }
        return Color(nsColor: mixed)
    }
}

extension NSApplication {
    /// Brings Halo forward (for AirDrop and the color picker).
    func activateHalo() {
        if #available(macOS 14, *) { activate() } else { activate(ignoringOtherApps: true) }
    }
}
