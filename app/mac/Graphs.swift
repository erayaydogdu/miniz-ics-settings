import SwiftUI

// Pictures of what the settings do. They show directions, not measured values.

struct GraphShape: Equatable {
    var start = 0.2, timeConstant = 0.5, curve = 0.5, top = 1.0, drag = 0.5
    var speed = 0.5, punch = 0.5, overshoot = 0.0, smooth = 0.5, band = 0.05
    var forceSmall = 0.5, forceLarge = 0.5

    init(_ b: Backup) {
        func level(_ id: String) -> Double? {
            guard let f = b.fields.first(where: { $0.id == id }), let v = b.value(f) else { return nil }
            switch f.kind {
            case .choice(let c): return c.firstIndex { $0.value == v }.map { Double($0) / Double(max(1, c.count - 1)) }
            case .range(let r): return (Double(v) - Double(r.lowerBound)) / Double(r.upperBound - r.lowerBound)
            case .raw: return nil
            }
        }
        func text(_ id: String) -> String? { b.fields.first { $0.id == id }.flatMap { f in b.value(f).map(f.text) } }
        start = 0.05 + 0.38 * (level("Throttle/Starting punch") ?? 0.3).squareRoot()
        timeConstant = level("Throttle/Motor time constant") ?? 0.5
        curve = level("Throttle/Curve") ?? 0.5
        drag = level("Throttle/Neutral brake") ?? 0.5
        if let max = level("Throttle/Maximum speed") { top = 0.64 + 0.22 * max }
        else { top = (text("Throttle/Motor type") == "Free" ? 0.77 : 0.64) + 0.09 * (level("Throttle/Motor timing") ?? 0) }
        speed = level("Steering/Speed") ?? 0.5
        punch = level("Steering/Punch") ?? 0.5
        band = 0.015 + 0.085 * (level("Steering/Dead band") ?? 0.5)
        switch text("Steering/Damping") {
        case "Smooth": (smooth, overshoot) = (1, 0)
        case "Mid-over": (smooth, overshoot) = (0.2, 0.07)
        case "Over": (smooth, overshoot) = (0, 0.14)
        default: (smooth, overshoot) = (0.6, 0)
        }
        if let g = level("Steering/Gain") { forceSmall = 0.3 + 0.6 * g; forceLarge = forceSmall }
        else {
            forceSmall = 0.12 + 0.4 * (level("Steering/Power L") ?? 0.5)
            forceLarge = 0.3 + 0.65 * (level("Steering/Power H") ?? 0.5)
        }
    }

    // All curves: x and y from 0 to 1.
    static let release = 0.68
    var firstPhase: Double { 0.34 - 0.2 * timeConstant }
    var secondPhase: Double { firstPhase + 0.24 }

    func rpm(_ x: Double) -> Double {
        let knee = start + (top - start) * 0.55
        if x < firstPhase { return start + (knee - start) * pow(x / firstPhase, 1.6) }
        if x < secondPhase {
            let p = (x - firstPhase) / 0.24
            return knee + (top - knee) * pow(p, [2.2, 1.0, 0.45][Int((curve * 2).rounded())])
        }
        if x < Self.release { return top }
        return max(0, top * (1 - (x - Self.release) / (0.32 - 0.2 * drag)))
    }
    func angle(_ x: Double) -> Double {
        let t = 0.62 - 0.36 * speed
        guard x < t else {
            let after = (x - t) / 0.12
            return 0.72 * (1 + overshoot * sin(after * .pi) * exp(-after * 0.7))
        }
        let raw = pow(x / t, 2.0 - 1.4 * punch)
        return 0.72 * (raw + smooth * 0.6 * (1 - pow(1 - raw, 1.8) - raw))
    }
    func force(_ x: Double) -> Double {
        let blend = min(1, max(0, (x - 0.3) / 0.4))
        return x < band ? 0 : forceSmall + (forceLarge - forceSmall) * blend * blend * (3 - 2 * blend)
    }
}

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
