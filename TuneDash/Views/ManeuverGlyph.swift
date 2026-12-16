import SwiftUI
import TuneDashCore

/// The turn arrow for a maneuver, drawn at the angle the road actually turns,
/// in the current foreground style.
struct ManeuverGlyph: View {
    let maneuver: Maneuver

    var body: some View {
        switch maneuver {
        case .arrive:
            Image(systemName: "flag.checkered")
                .resizable()
                .scaledToFit()
                .padding(4)
        case .turn(nil):
            Image(systemName: "arrow.triangle.turn.up.right.diamond")
                .resizable()
                .scaledToFit()
        case .turn(let angle?):
            Canvas { context, size in
                Self.drawTurn(Self.shown(angle), in: &context, size: size)
            }
        case .roundabout(let angle):
            Canvas { context, size in
                Self.drawRoundabout(angle.map(Self.shown), in: &context, size: size)
            }
        }
    }

    /// Small bends become a clear "keep left/right"; nearly straight stays straight.
    private static func shown(_ angle: Double) -> Double {
        let size = abs(angle)
        if size < 4 { return 0 }
        return (angle < 0 ? -1 : 1) * min(max(size, 35), 180)
    }

    private static func drawTurn(_ angle: Double, in context: inout GraphicsContext, size: CGSize) {
        let s = min(size.width, size.height)
        let o = CGPoint(x: (size.width - s) / 2, y: (size.height - s) / 2)
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        let line = StrokeStyle(lineWidth: 0.12 * s, lineCap: .round, lineJoin: .round)

        if abs(angle) >= 155 {
            // U-turn: up, over the top and back down on the turning side.
            let side = angle < 0 ? -1.0 : 1.0
            let up = 0.5 - 0.14 * side
            let down = 0.5 + 0.14 * side
            var path = Path()
            path.move(to: p(up, 0.9))
            path.addLine(to: p(up, 0.4))
            path.addArc(
                center: p(0.5, 0.4), radius: 0.14 * s,
                startAngle: .degrees(side < 0 ? 0 : 180), endAngle: .degrees(side < 0 ? 180 : 0),
                clockwise: side < 0
            )
            path.addLine(to: p(down, 0.52))
            context.stroke(path, with: .foreground, style: line)
            context.fill(head(at: p(down, 0.52), direction: CGVector(dx: 0, dy: 1), size: s), with: .foreground)
            return
        }

        let radians = angle * .pi / 180
        let d = CGVector(dx: sin(radians), dy: -cos(radians))
        // Shift the junction against the turn so the glyph stays centered.
        // Raise it for sharp turns, which come back down.
        let j = (x: 0.5 - 0.14 * d.dx, y: 0.56 - 0.16 * max(d.dy, 0))
        var path = Path()
        path.move(to: p(j.x, 0.92))
        path.addLine(to: p(j.x, j.y + 0.1))
        path.addQuadCurve(to: p(j.x + 0.1 * d.dx, j.y + 0.1 * d.dy), control: p(j.x, j.y))
        let end = p(j.x + 0.3 * d.dx, j.y + 0.3 * d.dy)
        path.addLine(to: end)
        context.stroke(path, with: .foreground, style: line)
        context.fill(head(at: end, direction: d, size: s), with: .foreground)
    }

    private static func drawRoundabout(_ angle: Double?, in context: inout GraphicsContext, size: CGSize) {
        let s = min(size.width, size.height)
        let o = CGPoint(x: (size.width - s) / 2, y: (size.height - s) / 2)
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        let radius = 0.17
        let ringWidth = 0.07
        // Stop the legs at the ring's outer edge, so their round caps stay inside the stroke.
        let edge = radius + ringWidth / 2
        let exit = min(abs(angle ?? 0), 150) * ((angle ?? 0) < 0 ? -1 : 1) * .pi / 180
        let d = CGVector(dx: sin(exit), dy: -cos(exit))
        let c = (x: 0.5 - (angle == nil ? 0 : 0.1 * d.dx), y: 0.46)

        var ring = Path()
        ring.addEllipse(in: CGRect(origin: p(c.x - radius, c.y - radius), size: CGSize(width: 2 * radius * s, height: 2 * radius * s)))
        context.stroke(ring, with: .foreground, style: StrokeStyle(lineWidth: ringWidth * s))

        let line = StrokeStyle(lineWidth: 0.12 * s, lineCap: .round, lineJoin: .round)
        var entry = Path()
        entry.move(to: p(c.x, 0.94))
        entry.addLine(to: p(c.x, c.y + edge))
        context.stroke(entry, with: .foreground, style: line)

        guard angle != nil else { return }
        var leg = Path()
        leg.move(to: p(c.x + edge * d.dx, c.y + edge * d.dy))
        let end = p(c.x + (edge + 0.1) * d.dx, c.y + (edge + 0.1) * d.dy)
        leg.addLine(to: end)
        context.stroke(leg, with: .foreground, style: line)
        context.fill(head(at: end, direction: d, size: s), with: .foreground)
    }

    /// An arrowhead whose base is centered on `base`, pointing along `direction`.
    private static func head(at base: CGPoint, direction d: CGVector, size s: CGFloat) -> Path {
        let length = 0.17 * s
        let half = 0.15 * s
        var path = Path()
        path.move(to: CGPoint(x: base.x + d.dx * length, y: base.y + d.dy * length))
        path.addLine(to: CGPoint(x: base.x - d.dy * half, y: base.y + d.dx * half))
        path.addLine(to: CGPoint(x: base.x + d.dy * half, y: base.y - d.dx * half))
        path.closeSubpath()
        return path
    }
}

#Preview {
    let maneuvers: [Maneuver] = [
        .turn(0), .turn(-13), .turn(84), .turn(-92), .turn(135), .turn(-175),
        .roundabout(81), .roundabout(-80), .roundabout(0), .roundabout(nil), .turn(nil), .arrive,
    ]
    LazyVGrid(columns: Array(repeating: GridItem(.fixed(64)), count: 4), spacing: 12) {
        ForEach(maneuvers.indices, id: \.self) { index in
            ManeuverGlyph(maneuver: maneuvers[index])
                .foregroundStyle(.white)
                .padding(10)
                .frame(width: 60, height: 60)
                .background(.orange, in: .rect(cornerRadius: 14))
        }
    }
    .padding()
    .background(.black)
}
