import CGtk
import Foundation

// Opens the real window and presses its buttons, with a simulated car instead of an adapter. Pictures go to the folder given.

nonisolated(unsafe) var window: MainWindow?

@MainActor func wait(_ ms: Int, until done: () -> Bool = { false }) {
    let end = Date().addingTimeInterval(Double(ms) / 1000)
    while Date() < end, !done() { if g_main_context_iteration(nil, 0) == 0 { usleep(3000) } }
    for _ in 0..<50 { g_main_context_iteration(nil, 0) }
}
func all(_ w: W) -> [W] {
    var list = [w], c = gtk_widget_get_first_child(w)
    while let k = c { list += all(k); c = gtk_widget_get_next_sibling(k) }
    return list
}
func texts(_ w: W) -> [String] { all(w).filter { gtk_widget_get_mapped($0) != 0 }.compactMap { ui_text_of($0).map { String(cString: $0) } } }
func find(_ w: W, _ text: String) -> W? { all(w).last { ui_is_button($0) != 0 && ui_text_of($0).map { String(cString: $0).replacingOccurrences(of: "_", with: "") } == text } }
@MainActor func press(_ w: W, _ text: String) {
    guard let b = find(w, text), gtk_widget_is_sensitive(b) != 0 else { check(false, "can press \(text)"); return }
    ui_click(b); wait(500)
}
func enabled(_ w: W, _ text: String) -> Bool { find(w, text).map { gtk_widget_is_sensitive($0) != 0 } ?? false }

@main struct UiTest {
    @MainActor static func main() throws {
        let data = URL(fileURLWithPath: CommandLine.arguments[1]), shots = CommandLine.arguments[2]
        func load(_ n: String) throws -> Backup { try Backup.decode(Data(contentsOf: data.appendingPathComponent(n))) }
        let ma = try load("ma030evo2_20261226.json"), mr04 = try load("mr04evo2_20261226.json"), ve = try load("mr03ve_original_20261226.json")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("miniz-ui-\(UUID())"); defer { try? FileManager.default.removeItem(at: tmp) }
        var g = Garage(root: tmp)
        let blue = try g.addCar("Blue AWD", for: ma); _ = try g.addCar("Old VE", for: ve); _ = try g.addCar("Red MR-04", for: mr04)
        _ = try g.save(ma, name: "Factory", car: blue)
        let rcp = try g.save(ma.applying(["Steering/Power L": 40, "Steering/Punch": 8, "Throttle/Reverse timing": 17, "Throttle/Neutral brake": 10, "Throttle/Motor time constant": 30]), name: "RCP big track", car: blue)
        let car = WritableCar([0xC5: ma.bytes("steering")!, 0xC6: ma.bytes("throttle")!].merging(ma.bytes("info").map { [0xC7: $0] } ?? [:]) { a, _ in a }, evo2: true)
        let veCar = WritableCar([0xE5: ve.bytes("chassis")!, 0xC5: ve.bytes("steering")!, 0xA5: ve.bytes("throttle")!])

        let app = ui_app("io.github.erayaydogdu.miniz-settings.test")!
        on(app, "activate") {
            connectMainQueue()
            let store = Store(garage: g)
            nonisolated(unsafe) var ports: [Adapter] = []
            store.findPorts = { ports }
            let w = MainWindow(store: store, app: app); window = w
            let win = w.win
            @MainActor func shot(_ name: String, _ widget: W? = nil) { wait(700); check(ui_save_png(widget ?? win, shots + "/" + name + ".png") != 0, "picture \(name)") }
            ui_window_present(win); wait(800)
            check(texts(win).contains("Plug in the USB adapter") && !enabled(win, "Read car"), "no adapter: says so, Read car is off")
            var ok = false; w.askRisk { ok = true }; shot("risk"); press(win, "I understand"); check(ok, "the risk notice is accepted once")
            shot("empty")
            ports = [Adapter(path: car.path, product: "FT232R USB UART")]; wait(3000) { enabled(win, "Read car") }
            check(texts(win).contains("Adapter connected") && enabled(win, "Read car"), "plugging in is noticed by itself")

            press(win, "Read car"); check(store.busy == false || texts(win).contains("Working…"), "shows that it is working")
            wait(15000) { !store.busy }; wait(300)
            check(store.live?.blocks == ma.blocks, "reads the simulated MA-030 EVO2 \(store.error ?? "")")
            check(texts(win).contains("Is this Blue AWD?") && !enabled(win, "Write to car…"), "asks which car it is before anything can be written")
            shot("confirm-car")
            press(win, "Yes"); check(store.liveCar?.name == "Blue AWD" && texts(win).contains("No changes") && !texts(win).contains("Is this Blue AWD?") && texts(win).contains("Change"), "the car is confirmed")

            // Use the controls themselves
            let choices = all(w.body).filter { ui_is_choice($0) != 0 }, scales = all(w.body).filter { ui_is_scale($0) != 0 }
            check(choices.count >= 8 && scales.count >= 5, "controls are there (\(choices.count) lists, \(scales.count) sliders)")
            let before = ui_choice_get(choices[0]); ui_choice_set(choices[0], before + 1); wait(200)
            check(store.edits.count == 1 && enabled(win, "Write to car…"), "choosing from a list is one change \(store.edits)")
            ui_scale_set(scales[0], ui_scale_get(scales[0]) + 9); wait(200); check(store.edits.count == 2, "moving a slider is one change \(store.edits)")
            check(all(w.body).contains(scales[0]) && all(w.body).contains(choices[0]), "controls stay in place while changing")
            press(win, "Undo changes"); check(store.edits.isEmpty && ui_choice_get(choices[0]) == before, "undo puts the controls back")
            store.edits = ["Throttle/Starting punch": 40, "Throttle/Motor time constant": 30, "Steering/Punch": 4, "Steering/Power L": 50]; wait(200)
            check(texts(win).contains("Changes: 4"), "counts the changes"); shot("live")

            press(win, "Write to car…"); check(car.writes.isEmpty && texts(win).contains("Write these changes to Blue AWD?"), "asks before writing"); shot("write")
            press(win, "Cancel"); check(car.writes.isEmpty && store.edits.count == 4, "cancel writes nothing and keeps the changes")
            press(win, "Write to car…"); press(win, "Write to car"); wait(30000) { !store.busy && store.live?.blocks != ma.blocks }; wait(300)
            check(car.writes.count == 2 && store.notice?.hasPrefix("Written.") == true && store.live?.value(ma.fields.first { $0.id == "Throttle/Starting punch" }!) == 40, "writes to the simulated car and reads it again \(store.error ?? "")")
            check(store.garage.setups[blue.id]?.contains { $0.automatic && $0.backup.blocks == ma.blocks } == true, "the old settings are backed up first"); shot("written")

            press(win, "Save setup…"); check(!enabled(win, "Save"), "a setup needs a name"); shot("save")
            if let e = all(win).last(where: { ui_is_entry($0) != 0 }) { ui_entry_set(e, "Evening") }
            wait(100); press(win, "Save"); check(store.garage.setups[blue.id]?.contains { $0.name == "Evening" } == true && texts(win).contains("Evening"), "saves a setup under its name")
            store.selection = .setup(rcp); wait(300); check(texts(win).contains("Use on connected car…"), "a saved setup compares with the car"); shot("saved")
            press(win, "Use on connected car…"); check(!store.edits.isEmpty && store.selection == .live, "a saved setup fills in the changes")
            press(win, "Undo changes"); press(win, "Factory settings…"); check(!store.edits.isEmpty && store.notice?.contains("Kyosho's defaults") == true, "factory settings fill in changes only")
            let writes = car.writes.count
            store.prompt = .renameSetup(store.garage.setups[blue.id]!.first { $0.name == "Evening" }!); wait(500)
            if let e = all(win).last(where: { ui_is_entry($0) != 0 }) { ui_entry_set(e, "Night") }
            press(win, "Save"); check(texts(win).contains("Night") && !texts(win).contains("Evening"), "renames a setup")

            // A file to share, out and in again
            let file = tmp.appendingPathComponent("shared.json"); store.export(to: file); store.open(file); wait(300)
            check(store.error == nil && store.foreign != nil && texts(win).contains("Opened file") && !enabled(win, "Save setup…"), "opens a shared file \(store.error ?? "")"); shot("opened")

            // The real file windows
            func top() -> Set<UnsafeMutablePointer<GtkWidget>> { var s = Set<W>(), l = gtk_window_list_toplevels(); while let k = l { s.insert(k.pointee.data.assumingMemoryBound(to: GtkWidget.self)); l = k.pointee.next }; return s }
            var known = top(); w.openFile(); wait(1200); var new = top().subtracting(known)
            check(new.count == 1, "Open file… opens a file window"); if let f = new.first { press(f, "Cancel") }
            store.notice = nil; known = top(); w.exportFile(); wait(1200); new = top().subtracting(known)
            check(new.count == 1, "Export… opens a file window"); if let f = new.first { press(f, "Save"); wait(800) }
            check(store.notice?.hasPrefix("Exported") == true && store.error == nil, "Export… saves the file: \(store.notice ?? store.error ?? "nothing")")
            store.selection = .live; wait(200)
            let info = all(w.body).first { String(cString: gtk_widget_get_name($0)) == "GtkMenuButton" && gtk_widget_has_css_class($0, "info") != 0 }
            if let info { ui_menu_open(info); wait(400); check(texts(info).contains { $0.hasPrefix("Kyosho's default") } || texts(info).count > 1, "the info button explains the setting"); shot("info", all(info).first { String(cString: gtk_widget_get_name($0)) == "GtkPopover" }) } else { check(false, "info button") }

            // An older car, and one that does not answer
            store.edits = [:]; ports = [Adapter(path: veCar.path, product: nil)]; wait(2500) { store.port == veCar.path }
            press(win, "Read car"); wait(15000) { !store.busy }; wait(300); check(store.live?.carName == "MR-03 VE" && store.suggested?.name == "Old VE", "reads the simulated MR-03 VE \(store.error ?? "")")
            press(win, "Yes"); shot("ve")
            let silent = pretendCar([:]); ports = [Adapter(path: silent, product: nil)]; wait(2500) { store.port == silent }
            press(win, "Read car"); wait(20000) { !store.busy }; wait(300); check(store.error != nil && texts(win).contains(store.error!), "a silent car gives a clear message: \(store.error ?? "none")"); shot("error")
            check(car.writes.count == writes, "nothing more was written")
            ports = []; wait(2500) { store.port.isEmpty }; check(texts(win).contains("Plug in the USB adapter"), "unplugging is noticed")
            ui_window_present(w.guide); wait(700); shot("guide", w.guide)
            ui_app_quit(app)
        }
        _ = ui_app_run(app)
        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
    }
}
