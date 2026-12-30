import CGtk
import Foundation

let appVersion = "1.0.1"
let projectPage = "https://github.com/erayaydogdu/miniz-ics-settings"

func guideWindow() -> W {
    let all = box(22)
    func section(_ title: String, _ lines: [String], numbered: Bool = false) {
        let s = box(6, [label(title, "title-4")])
        for (i, l) in lines.enumerated() {
            let n = label(numbered ? "\(i + 1)." : "•", "dim-label"); ui_label_width(n, 3, 3, 1); gtk_widget_set_valign(n, GTK_ALIGN_START)
            let t = richText(l); gtk_widget_set_hexpand(t, 1)
            ui_box_append(s, box(vertical: false, 8, [n, t]))
        }
        ui_box_append(all, s)
    }
    section("Read your car", [
        "Switch the car off and plug in the cable.",
        "Hold the car's **pairing button** while you switch it on. Every model needs this.",
        "Press **Read car**. The app finds the model by itself.",
        "Give the car a name. Next time, the app suggests which car it is and you confirm it.",
    ], numbered: true)
    section("Change settings", [
        "Press **Save setup…** first, so you can always go back.",
        "Change what you like. The **ⓘ** next to each setting explains it.",
        "Press **Write to car…** and check the list of changes.",
        "Keep the car on and the cable still until the app says the settings match.",
    ], numbered: true)
    section("USB adapter", [
        "Use any adapter that fits the car's one-wire ICS plug and shows up as a serial port. The app lists every one it finds.",
        "**The first time:** Ubuntu must allow your user to use USB serial adapters. Run this once in a terminal, then restart the computer: <sudo usermod -aG dialout $USER>".replacingOccurrences(of: "<", with: "**").replacingOccurrences(of: ">", with: "**"),
        "Only a self-wired FT232RL board has been tried on real cars so far, on a Mac. [How that one is wired](\(projectPage)/blob/main/docs/ft232rl.md)",
    ])
    section("Share setups", [
        "**Export…** saves the setup you are looking at as a file. It holds the car's settings and calibration values, not your name or your car's name.",
        "**Open file…** shows a setup from someone else. **Add to my garage** keeps it. Files from the Mac app work here too.",
        "A setup fits only the same model with the same firmware. Your car's calibration is never overwritten.",
    ])
    section("If something goes wrong", [
        "**The car did not answer:** switch it off, then hold the pairing button while switching it on. Then check the plug and the batteries.",
        "**Nothing came back, not even our own signal:** the app expects to hear its own signal back on the one wire. Check the adapter's wiring.",
        "**Plug in the USB adapter:** try another USB cable, since many only charge, and plug straight into the computer.",
        "**Wrong settings after a write:** open Automatic backups under your car and use the newest one.",
    ])
    ui_box_append(all, richText("[Project page](\(projectPage)) · [Report a problem](\(projectPage)/issues)"))
    ui_box_append(all, label("Version \(appVersion) for Ubuntu, in development. Not made or approved by Kyosho. Mini-Z is a Kyosho trademark.", "caption", "dim-label", wrap: true))
    ui_margin(all, 24)
    let w = ui_window(nil, "Mini-Z Settings Help", 680, 680)!
    ui_window_content(w, ui_page(adw_header_bar_new(), ui_scroll(all, 0), nil)); ui_window_hide_on_close(w)
    return w
}
