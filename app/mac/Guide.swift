import AppKit
import SwiftUI

let projectPage = URL(string: "https://github.com/erayaydogdu/miniz-ics-settings")!

struct GuideView: View {
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    private func section(_ title: String, _ lines: [String], numbered: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title3.bold())
            ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(numbered ? "\(i + 1)." : "•").foregroundStyle(.secondary).frame(width: 18, alignment: .trailing)
                    Text(.init(l)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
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
                    "Use any adapter that fits the car's one-wire ICS plug and shows up as a serial port on your Mac. The app lists every one it finds.",
                    "Follow your adapter's own instructions for connecting it. Some need a driver.",
                    "Only a self-wired FT232RL board has been tried on real cars so far. [How that one is wired](\(projectPage)/blob/main/docs/ft232rl.md)",
                ])
                section("Share setups", [
                    "**Export…** saves the setup you are looking at as a file. It holds the car's settings and calibration values, not your name or your car's name.",
                    "**Open file…** shows a setup from someone else. **Add to my garage** keeps it.",
                    "A setup fits only the same model with the same firmware. Your car's calibration is never overwritten.",
                ])
                section("If something goes wrong", [
                    "**The car did not answer:** switch it off, then hold the pairing button while switching it on. Then check the plug and the batteries.",
                    "**Nothing came back, not even our own signal:** the app expects to hear its own signal back on the one wire. Check the adapter's wiring.",
                    "**Plug in the USB adapter:** try another USB cable, since many only charge, and plug straight into the Mac. Your adapter may need a driver.",
                    "**Wrong settings after a write:** open Automatic backups under your car and use the newest one.",
                ])
                HStack { Link("Project page", destination: projectPage); Text("·"); Link("Report a problem", destination: projectPage.appendingPathComponent("issues")) }
                Text("Version \(Self.version). Not made or approved by Kyosho. Mini-Z is a Kyosho trademark.").font(.caption).foregroundStyle(.secondary)
            }.padding(24).frame(maxWidth: 660, alignment: .leading)
        }.frame(minWidth: 640, idealWidth: 680, minHeight: 480, idealHeight: 760)
    }
}

/// Shown until the user accepts it once.
struct RiskNotice: View {
    let accept: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Before you start").font(.title2.bold())
            Text("This is a hobby project. It is not made or approved by Kyosho.")
            Text("**Reading** a car changes nothing on it. **Writing** with an adapter not made by Kyosho could damage the car's board. Wrong wiring could damage the car, the adapter or your Mac. Which adapter you use is your choice.")
            Text("You use it at your own risk, without any warranty.")
            HStack {
                Button("Quit") { NSApplication.shared.terminate(nil) }
                Spacer()
                Button("I understand", action: accept).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }.padding(.top, 4)
        }.fixedSize(horizontal: false, vertical: true).padding(24).frame(width: 440)
    }
}
