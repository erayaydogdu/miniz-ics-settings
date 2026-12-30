import CGtk
import Foundation

struct Line {
    let curve: (Double) -> Double
    var ghost: ((Double) -> Double)? = nil
    var band: (center: Double, half: Double)? = nil
    var marks: [(x: Double, y: Double, name: String, sx: Double, sy: Double)] = []   // sx, sy: side of the text, 0 to 1
}

/// Same curves, marks and places as the Mac app's graphs.
func throttleLine(_ s: GraphShape, _ o: GraphShape?) -> Line {
    Line(curve: s.rpm, ghost: o?.rpm, marks: [
        (0.015, s.start, "Starting punch", 1, 1), (s.firstPhase * 0.75, s.rpm(s.firstPhase * 0.75), "Time constant", 1, 0.5),
        (s.firstPhase + 0.13, s.rpm(s.firstPhase + 0.13), "Curve", 1, 0.5), (0.55, s.top, "Top speed", 0.5, 0), (0.76, s.rpm(0.76), "Neutral brake", 0, 0.5)])
}
func wheelLine(_ s: GraphShape, _ o: GraphShape?) -> Line {
    Line(curve: s.angle, ghost: o?.angle, band: (0.72, s.band), marks: [
        (0.07, s.angle(0.07), "Punch", 1, 0.5), (0.62 - 0.36 * s.speed, 0.72, "Speed", 0.5, 0), (0.88, 0.72, "Dead band", 0.5, 1)])
}
func forceLine(_ s: GraphShape, _ o: GraphShape?, twoForces: Bool) -> Line {
    Line(curve: s.force, ghost: o?.force, marks: twoForces ? [(0.2, s.force(0.2), "Power L", 0.5, 0), (0.85, s.force(0.85), "Power H", 0.5, 0)] : [(0.5, s.force(0.5), "Gain", 0.5, 0)])
}

func graph(_ title: String, _ xName: String, _ line: @escaping () -> Line) -> (view: W, area: W) {
    let area = Drawing { w, c, width, height in
        let l = line(), text = ui_color(w), accent = ui_accent()
        let left = 4.0, top = 6.0, right = width - 4, bottom = height - 4
        func at(_ x: Double, _ y: Double) -> (Double, Double) { (left + x * (right - left), bottom - y * (bottom - top)) }
        func color(_ g: GdkRGBA, _ a: Double) { cairo_set_source_rgba(c, Double(g.red), Double(g.green), Double(g.blue), a) }
        func trace(_ f: (Double) -> Double) { for i in 0...240 { let x = Double(i) / 240, p = at(x, f(x)); i == 0 ? cairo_move_to(c, p.0, p.1) : cairo_line_to(c, p.0, p.1) } }
        if let b = l.band {
            let p = at(0, b.center + b.half), q = at(1, b.center - b.half)
            color(text, 0.14); cairo_rectangle(c, p.0, p.1, q.0 - p.0, q.1 - p.1); cairo_fill(c)
        }
        color(text, 0.55); cairo_set_line_width(c, 1)
        for (i, p) in [at(0, 1), at(0, 0), at(1, 0)].enumerated() { i == 0 ? cairo_move_to(c, p.0, p.1) : cairo_line_to(c, p.0, p.1) }
        cairo_stroke(c)
        if let ghost = l.ghost {
            var dash = [5.0, 4.0]; cairo_set_dash(c, &dash, 2, 0); cairo_set_line_width(c, 1.5); trace(ghost); cairo_stroke(c); cairo_set_dash(c, nil, 0, 0)
        }
        color(accent, 1); cairo_set_line_width(c, 2.5); cairo_set_line_join(c, CAIRO_LINE_JOIN_ROUND); trace(l.curve); cairo_stroke(c)
        for m in l.marks {
            let p = at(m.x, m.y)
            color(text, 1); cairo_arc(c, p.0, p.1, 2.5, 0, 2 * .pi); cairo_fill(c)
            var tw: Int32 = 0, th: Int32 = 0
            let t = ui_layout(w, m.name, &tw, &th), sw = Double(tw), sh = Double(th)
            let x = min(max(p.0 + (m.sx - 0.5) * (sw + 12), left + sw / 2 + 3), right - sw / 2)
            let y = min(max(p.1 + (m.sy - 0.5) * (sh + 8), sh / 2), bottom - sh / 2 - 1)
            cairo_move_to(c, x - sw / 2, y - sh / 2); pango_cairo_show_layout(c, t); ui_layout_free(t)
        }
    }.area(height: 150)
    gtk_widget_set_hexpand(area, 1)
    ui_name(area, "\(title). \(line().marks.map(\.name).joined(separator: ", "))")
    let x = label(xName, "caption", "dim-label"); gtk_widget_set_halign(x, GTK_ALIGN_END)
    let view = box(4, [label(title, "caption-heading"), area, x])
    gtk_widget_add_css_class(view, "graph"); gtk_widget_set_hexpand(view, 1)
    return (view, area)
}
