import Foundation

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
