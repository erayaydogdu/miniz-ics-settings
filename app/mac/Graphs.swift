import SwiftUI

struct ThrottleGraph: View {
    let shown: GraphShape, other: GraphShape?
    var body: some View {
        Graph(title: "Motor speed over time", xName: "Time", curve: shown.rpm, ghost: other?.rpm, marks: [
            (0.015, shown.start, "Starting punch", .bottomTrailing),
            (shown.firstPhase * 0.75, shown.rpm(shown.firstPhase * 0.75), "Time constant", .trailing),
            (shown.firstPhase + 0.13, shown.rpm(shown.firstPhase + 0.13), "Curve", .trailing),
            (0.55, shown.top, "Top speed", .top),
            (0.76, shown.rpm(0.76), "Neutral brake", .leading)]).frame(height: 180)
    }
}

struct SteeringGraphs: View {
    let shown: GraphShape, other: GraphShape?, hasTwoForces: Bool
    var body: some View {
        HStack(spacing: 10) {
            Graph(title: "Wheel movement over time", xName: "Time", curve: shown.angle, ghost: other?.angle, band: (0.72, shown.band), marks: [
                (0.07, shown.angle(0.07), "Punch", .trailing),
                (0.62 - 0.36 * shown.speed, 0.72, "Speed", .top),
                (0.88, 0.72, "Dead band", .bottom)])
            Graph(title: "Steering force", xName: "Size of movement", curve: shown.force, ghost: other?.force,
                  marks: hasTwoForces ? [(0.2, shown.force(0.2), "Power L", .top), (0.85, shown.force(0.85), "Power H", .top)]
                                      : [(0.5, shown.force(0.5), "Gain", .top)])
        }.frame(height: 180)
    }
}

struct Graph: View {
    let title: String, xName: String
    let curve: (Double) -> Double
    var ghost: ((Double) -> Double)? = nil
    var band: (center: Double, half: Double)? = nil
    var marks: [(x: Double, y: Double, name: String, side: UnitPoint)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold())
            Canvas { c, size in
                let area = CGRect(x: 4, y: 6, width: size.width - 8, height: size.height - 10)
                func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: area.minX + x * area.width, y: area.maxY - y * area.height) }
                func line(_ f: (Double) -> Double) -> Path {
                    Path { p in for i in 0...240 { let x = Double(i) / 240; i == 0 ? p.move(to: at(x, f(x))) : p.addLine(to: at(x, f(x))) } }
                }
                if let band {
                    let a = at(0, band.center + band.half), b = at(1, band.center - band.half)
                    c.fill(Path(CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)), with: .color(.secondary.opacity(0.2)))
                }
                c.stroke(Path { p in p.move(to: at(0, 1)); p.addLine(to: at(0, 0)); p.addLine(to: at(1, 0)) }, with: .color(.secondary), lineWidth: 1)
                if let ghost { c.stroke(line(ghost), with: .color(.secondary), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) }
                c.stroke(line(curve), with: .color(.accentColor), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                for m in marks {
                    let p = at(m.x, m.y)
                    c.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(.primary))
                    let t = c.resolve(Text(m.name).font(.system(size: 10)).foregroundStyle(.primary))
                    let s = t.measure(in: size)
                    var o = CGPoint(x: p.x + (m.side.x - 0.5) * (s.width + 12), y: p.y + (m.side.y - 0.5) * (s.height + 8))
                    o.x = min(max(o.x, area.minX + s.width / 2 + 3), area.maxX - s.width / 2)
                    o.y = min(max(o.y, s.height / 2), area.maxY - s.height / 2 - 1)
                    c.draw(t, at: o)
                }
            }.accessibilityLabel("\(title). \(marks.map(\.name).joined(separator: ", "))")
            Text(xName).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
        }.padding(8).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }
}
