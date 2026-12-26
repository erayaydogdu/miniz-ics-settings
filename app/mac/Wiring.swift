import SwiftUI

/// Not part of the app: the tests draw this for docs/ft232rl.md.
/// The adapter wiring, drawn so it can be followed without reading electronics diagrams.
struct WiringDrawing: View {
    private let pins = ["DTR", "RXD", "TXD", "VCC", "CTS", "GND"]
    var body: some View {
        Canvas { g, _ in
            func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ anchor: UnitPoint = .center, bold: Bool = false, dim: Bool = false) {
                g.draw(Text(s).font(.system(size: 12, weight: bold ? .semibold : .regular)).foregroundStyle(dim ? .secondary : .primary), at: CGPoint(x: x, y: y), anchor: anchor)
            }
            func line(_ points: [CGPoint], _ c: Color) {
                var p = Path(); p.addLines(points); g.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            func box(_ r: CGRect) {
                let p = Path(roundedRect: r, cornerRadius: 8)
                g.fill(p, with: .color(.gray.opacity(0.18))); g.stroke(p, with: .color(.gray.opacity(0.6)))
            }
            func dot(_ x: CGFloat, _ y: CGFloat, _ c: Color) { g.fill(Path(ellipseIn: CGRect(x: x - 5, y: y - 5, width: 10, height: 10)), with: .color(c)) }

            box(CGRect(x: 10, y: 30, width: 150, height: 190)); text("FT232RL board", 85, 16, bold: true); text("jumper on 3.3 V", 24, 206, .leading, dim: true)
            box(CGRect(x: 430, y: 30, width: 130, height: 190)); text("Car's ICS plug", 495, 16, bold: true)
            let y = { (i: Int) in CGFloat(50 + i * 26) }, py = { (i: Int) in CGFloat(63 + i * 39) }
            let signal = Color.blue, ground = Color.gray
            line([CGPoint(x: 160, y: y(1)), CGPoint(x: 360, y: y(1)), CGPoint(x: 360, y: py(1)), CGPoint(x: 430, y: py(1))], signal)
            line([CGPoint(x: 160, y: y(2)), CGPoint(x: 360, y: y(2))], signal)
            line([CGPoint(x: 160, y: y(5)), CGPoint(x: 430, y: py(3))], ground)
            let r = CGRect(x: 215, y: y(2) - 9, width: 92, height: 18)
            g.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(Color(red: 0.85, green: 0.7, blue: 0.45)))
            g.draw(Text("1k resistor").font(.system(size: 11, weight: .semibold)).foregroundStyle(.black), at: CGPoint(x: r.midX, y: r.midY))
            for (i, p) in pins.enumerated() {
                let used = [1: signal, 2: signal, 5: ground][i]
                text(p, 146, y(i), .trailing, bold: used != nil, dim: used == nil); dot(160, y(i), used ?? .gray.opacity(0.35))
            }
            for i in 0..<4 {
                let used = [1: signal, 3: ground][i]
                text(["1  not used", "2  signal", "3  not used", "4  ground"][i], 444, py(i), .leading, bold: used != nil, dim: used == nil); dot(430, py(i), used ?? .gray.opacity(0.35))
            }
            dot(360, y(2), signal)
        }.frame(width: 570, height: 230)
            .accessibilityElement().accessibilityLabel("RXD goes straight to plug pin 2. TXD goes through a 1k resistor to the same pin 2. GND goes to plug pin 4. Nothing else is connected.")
    }
}
