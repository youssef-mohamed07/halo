import SwiftUI

/// Saturated, slowly moving mesh gradient with drifting light orbs. Sits under the glass.
struct AuroraView: View {
    let colors: [Color]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                if #available(macOS 15, *) {
                    MeshGradient(width: 3, height: 3, points: Self.points(t), colors: colors, smoothsColors: true)
                } else {
                    // Before macOS 15: a drifting diagonal gradient under the orbs.
                    LinearGradient(colors: [colors[safe: 0], colors[safe: 4], colors[safe: 8]],
                                   startPoint: UnitPoint(x: 0.5 + 0.5 * sin(t * 0.2), y: 0),
                                   endPoint: UnitPoint(x: 0.5 - 0.5 * sin(t * 0.2), y: 1))
                }
                Orbs(colors: colors, t: t)
            }
        }
    }

    private static func points(_ t: Double) -> [SIMD2<Float>] {
        func w(_ speed: Double, _ amount: Double, _ phase: Double = 0) -> Float {
            Float(0.5 + amount * sin(t * speed + phase))
        }
        return [
            SIMD2(0, 0), SIMD2(w(0.5, 0.2), 0), SIMD2(1, 0),
            SIMD2(0, w(0.6, 0.25, 1)), SIMD2(w(0.45, 0.22, 2), w(0.7, 0.22, 3)), SIMD2(1, w(0.55, 0.25, 4)),
            SIMD2(0, 1), SIMD2(w(0.4, 0.2, 5), 1), SIMD2(1, 1),
        ]
    }
}

private struct Orbs: View {
    let colors: [Color]
    let t: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                orb(colors[safe: 1], size: h * 0.9, x: w * (0.25 + 0.12 * sin(t * 0.33)), y: h * (0.6 + 0.2 * cos(t * 0.41)))
                orb(colors[safe: 5], size: h * 0.7, x: w * (0.7 + 0.15 * cos(t * 0.27)), y: h * (0.45 + 0.25 * sin(t * 0.37)))
                orb(.white, size: h * 0.35, x: w * (0.5 + 0.3 * sin(t * 0.21)), y: h * (0.8 + 0.1 * cos(t * 0.5)))
                    .opacity(0.25)
            }
        }
    }

    private func orb(_ color: Color, size: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .blur(radius: size * 0.35)
            .position(x: x, y: y)
            .blendMode(.plusLighter)
            .opacity(0.55)
    }
}

extension Array where Element == Color {
    subscript(safe index: Int) -> Color { isEmpty ? .clear : self[index % count] }
}
