import SwiftUI

/// What the small instruments change with the look. They keep their shape in both; the
/// German look prints them in pale green DIN figures on matt black, with a white needle
/// on a chrome hub.
extension DashLook {
    /// Ticks, figures and names.
    var printing: Color {
        switch self {
        case .british: Vintage.ivory
        case .german: German.green
        }
    }

    var needle: Color {
        switch self {
        case .british: Vintage.ivory
        case .german: German.needle
        }
    }

    var warning: Color {
        switch self {
        case .british: Vintage.ruby
        case .german: German.red
        }
    }

    /// Figures and names on the small instruments.
    func figureFont(_ size: CGFloat) -> Font {
        switch self {
        case .british: Vintage.font(size)
        case .german: German.font(size * 1.08)
        }
    }

    /// The face inside the bezel.
    func drawSmallFace(_ context: inout GraphicsContext, center c: CGPoint, radius r: CGFloat, faceRadius: CGFloat) {
        switch self {
        case .british: InstrumentCase.drawFace(&context, center: c, radius: r, faceRadius: faceRadius)
        case .german: German.drawFace(&context, c, r, faceRadius: faceRadius)
        }
    }
}

/// The boss over a small instrument's pivot: black in the British look, a chrome cone in
/// the German one.
struct SmallHub: View {
    var look: DashLook
    var r: CGFloat
    /// Diameter as a fraction of `r`.
    var size: CGFloat

    var body: some View {
        switch look {
        case .british:
            Circle()
                .fill(RadialGradient(
                    colors: [Color(white: 0.3), Color(white: 0.03)],
                    center: UnitPoint(x: 0.38, y: 0.32), startRadius: 0, endRadius: r * size / 2
                ))
                .frame(width: r * size, height: r * size)
                .shadow(color: .black.opacity(0.6), radius: r * 0.02, x: r * 0.01, y: r * 0.02)
        case .german:
            German.Hub(r: r, size: size)
        }
    }
}
