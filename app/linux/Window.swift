import CGtk
import Foundation

private let css = """
/* Blue as on the Mac: orange already means "on the connected car" here, and is Ubuntu's own colour. */
:root { --accent-bg-color: #3584e4; --accent-fg-color: white; }
.dot { min-width: 9px; min-height: 9px; border-radius: 99px; }
.dot.green { background: #2ec27e; } .dot.orange { background: #ff7800; }
.now { color: #ff7800; font-size: 0.85em; }
.graph { padding: 8px; border-radius: 8px; background: alpha(currentColor, 0.05); }
.group { padding: 12px; }
.group dropdown > button, .group .step { min-height: 26px; padding-top: 0; padding-bottom: 0; }
.group .step { min-width: 26px; padding: 0; }
.group .info > button { min-height: 20px; min-width: 20px; padding: 0 2px; opacity: 0.55; font-weight: normal; font-size: 1.1em; }
.group .info > button:hover, .group .info > button:focus-visible { opacity: 1; }
.setups row .more { opacity: 0; } .setups row:hover .more, .setups row:selected .more, .setups row .more:focus-within { opacity: 1; }
.setups .more > button, .setups .fold { min-height: 24px; min-width: 24px; padding: 2px; }
.notice { color: @success_color; } .problem { color: @error_color; }
"""

@MainActor final class MainWindow {
    let store: Store, app: Raw?
    let win: W, list: W, body = box(12), footer = box(vertical: false, 8), messages = box(6), status = box(vertical: false, 8)
    let exportButton: W, saveButton: W, readButton: W, openButton: W
    let guide: W
    private var rowTargets: [Selection?] = [], openCars: [UUID: Bool] = [:], openBackups: Set<String> = []
    private var sideKey = "", bodyKey = "", footerKey = "", statusKey = "", messageKey = "", lastCar: UUID?
    private var updates: [Action] = []          // bring each control up to date without rebuilding it
    private var syncing = false                     // the app is changing a control, not the user
    private var promptShown: String?, confirmShown = false, trashShown: UUID?

    init(store: Store, app: Raw?) {
        self.store = store; self.app = app
        ui_css(css)
        win = ui_window(app, "Mini-Z Settings", 1180, 740)
        list = gtk_list_box_new(); gtk_widget_add_css_class(list, "navigation-sidebar"); gtk_widget_add_css_class(list, "setups")
        guide = guideWindow()
        let guide = self.guide
        exportButton = button("Export…", tip: "Saves this setup as a file to share with others") {}
        saveButton = button("Save setup…", tip: "Saves these settings under a name in your garage") {}
        readButton = button("Read car", "suggested-action") {}
        openButton = button("Open file…") {}
        let head = adw_header_bar_new()!; ui_header_no_title(head); ui_header_start(head, status)
        let helpButton = button("Help") { ui_window_present(guide) }
        for b in [readButton, saveButton, exportButton, helpButton] { ui_header_end(head, b) }
        ui_margin(messages, 0); gtk_widget_set_margin_start(messages, 16); gtk_widget_set_margin_end(messages, 16); gtk_widget_set_margin_top(messages, 8)
        gtk_widget_set_vexpand(body, 1)
        ui_margin(footer, 8)
        let openRow = box(vertical: false, 0, [openButton]); ui_margin(openRow, 8)
        let side = ui_page(adw_header_bar_new(), ui_scroll(list, 0), openRow)
        let main = ui_page(head, box(0, [messages, body]), footer)
        ui_window_content(win, ui_split(side, "Mini-Z Settings", main, "Settings"))
        on(exportButton, "clicked") { [unowned self] in exportFile() }
        on(saveButton, "clicked") { store.saveSetup() }
        on(readButton, "clicked") { store.read() }
        on(openButton, "clicked") { [unowned self] in openFile() }
        onArg(list, "row-selected") { [unowned self] row in
            let i = Int(ui_row_index(row))
            if !syncing, rowTargets.indices.contains(i), let t = rowTargets[i], store.selection != t { store.selection = t }
        }
        shortcut(win, "<Control>o") { [unowned self] in if !store.busy { openFile() } }
        shortcut(win, "<Control>e") { [unowned self] in if !store.busy { exportFile() } }
        shortcut(win, "F1") { ui_window_present(guide) }
        onStoreChange = { [unowned self] in MainActor.assumeIsolated { self.refresh() } }
        store.refreshPorts(); refresh()
        every(1500) { if !store.busy { store.refreshPorts() } }
    }

    func openFile() { chooseFile(win, "Open Setup File") { [store] in store.open($0) } }
    func exportFile() {
        guard store.backup != nil else { return }
        let unwritten = store.onLive && !store.edits.isEmpty
        chooseFile(win, unwritten ? "Export what is on the car now, without your unwritten changes" : "Export Setup", saveAs: Garage.safe(store.exportName) + ".json") { [store] in
            store.export(to: $0.pathExtension.lowercased() == "json" ? $0 : $0.appendingPathExtension("json"))
        }
    }

    // MARK: Keeping the screen up to date

    func refresh() {
        syncing = true; defer { syncing = false }
        if store.liveCar?.id != lastCar { lastCar = store.liveCar?.id; if let id = lastCar { openCars[id] = true } }
        func rebuild(_ old: inout String, _ new: String, _ make: () -> Void) { if old != new { old = new; make() } }
        let cars = store.garage.cars.map { "\($0.id)\($0.name)" }.joined()
        rebuild(&statusKey, "\(store.ports)\(store.port)\(store.busy)", makeStatus)
        rebuild(&messageKey, "\(store.error ?? "")\u{1}\(store.notice ?? "")", makeMessages)
        rebuild(&sideKey, "\(cars)\(store.allSetups.map(\.url.path))\(store.live != nil)\(store.live?.carName ?? "")\(store.liveCar?.id.uuidString ?? "")?\(store.suggested?.id.uuidString ?? "")\(openCars)\(openBackups.sorted())", makeSidebar)
        rebuild(&bodyKey, "\(cars)\(store.selection.map { "\($0)" } ?? "")\(String(describing: store.backup))\(String(describing: store.live))\(store.editable)\(store.liveCar?.id.uuidString ?? "")?\(store.suggested?.id.uuidString ?? "")\(store.liveStale)\(store.foreign != nil)", makeBody)
        rebuild(&footerKey, "\(store.editable)\(store.edits.count)\(store.suggested == nil)\(store.port)\(store.busy)\(store.viewed?.url.path ?? "")\(store.live != nil)\(store.liveStale)", makeFooter)
        updates.forEach { $0() }
        ui_list_select(list, Int32(rowTargets.firstIndex { $0 != nil && $0 == store.selection } ?? -1))
        let idle = !store.busy
        for w in [list, openButton, body] { gtk_widget_set_sensitive(w, idle ? 1 : 0) }
        gtk_widget_set_sensitive(exportButton, idle && store.backup != nil ? 1 : 0)
        gtk_widget_set_sensitive(saveButton, idle && store.backup != nil && store.foreign == nil && !(store.onLive && store.suggested != nil) ? 1 : 0)
        gtk_widget_set_sensitive(readButton, idle && !store.port.isEmpty ? 1 : 0)
        ui_button_text(readButton, store.busy ? "Working…" : "Read car")
        showQuestions()
    }

    private func makeStatus() {
        ui_box_clear(status)
        ui_box_append(status, dot(store.port.isEmpty ? "orange" : "green"))
        if store.ports.count > 1 {
            let d = ui_choice()!, ports = store.ports
            ports.forEach { ui_choice_add(d, $0.name) }
            ui_choice_set(d, Int32(ports.firstIndex { $0.path == store.port } ?? 0)); ui_name(d, "Adapter")
            gtk_widget_set_sensitive(d, store.busy ? 0 : 1)
            onChoice(d) { [store] in let i = Int(ui_choice_get(d)); if ports.indices.contains(i), store.port != ports[i].path { store.port = ports[i].path } }
            ui_box_append(status, d)
        } else {
            let l = label(store.port.isEmpty ? "Plug in the USB adapter" : "Adapter connected", "dim-label")
            if let name = store.ports.first?.name { gtk_widget_set_tooltip_text(l, name) }
            ui_box_append(status, l)
        }
    }

    private func makeMessages() {
        ui_box_clear(messages)
        for (text, look, picture) in [(store.error, "problem", "dialog-warning-symbolic"), (store.notice, "notice", "object-select-symbolic")] {
            guard let text else { continue }
            let l = label(text, look, wrap: true); ui_label_lines(l, 5); gtk_widget_set_hexpand(l, 1); gtk_widget_set_tooltip_text(l, text)
            let i = icon(picture, look); gtk_widget_set_valign(i, GTK_ALIGN_START)
            ui_box_append(messages, box(vertical: false, 8, [i, l]))
        }
        gtk_widget_set_visible(messages, store.error == nil && store.notice == nil ? 0 : 1)
    }

    // MARK: Garage

    private func makeSidebar() {
        ui_list_clear(list); rowTargets = []
        var inside = false      // rows that belong to a car sit a little to the right
        func add(_ w: W, _ target: Selection? = nil) { ui_list_append(list, ui_row(w, target == nil ? 0 : 1)); rowTargets.append(target) }
        func entry(_ picture: String, _ text: String, _ target: Selection, tip: String? = nil, more: W? = nil) {
            let l = label(text); ui_label_lines(l, 1); gtk_widget_set_hexpand(l, 1)
            let b = box(vertical: false, 8, [icon(picture), l] + [more].compactMap { $0 })
            if let tip { gtk_widget_set_tooltip_text(b, tip) }
            gtk_widget_set_margin_start(b, inside ? 28 : 0)
            add(b, target)
        }
        func setup(_ s: SavedSetup) {
            var items: [(String, Action)] = []
            if !s.automatic { items.append(("Rename…", { [store] in store.prompt = .renameSetup(s) })) }
            for c in store.garage.cars where c.kind == s.backup.carName && c.id != store.garage.car(of: s.url)?.id { items.append(("Move to \(c.name)", { [store] in store.move(s, to: c) })) }
            items.append(("Show in Files", { [win] in ui_show_folder(win, s.url.path, 1) }))
            items.append(("Move to Trash", { [store] in store.trash(s) }))
            let more = menu(nil, icon: "view-more-symbolic", items); gtk_widget_add_css_class(more, "more")
            let name = s.automatic ? s.backup.date.formatted(date: .abbreviated, time: .shortened) : s.name
            ui_name(more, "Options for \(name)")
            entry(s.automatic ? "document-open-recent-symbolic" : "document-properties-symbolic", name, .setup(s.url),
                  tip: s.automatic ? "\(s.backup.carName), saved before a write" : s.backup.date.formatted(date: .abbreviated, time: .shortened), more: more)
        }
        func fold(_ open: Bool, _ name: String, _ change: @escaping Action) -> W {
            let b = gtk_button_new_from_icon_name(open ? "pan-down-symbolic" : "pan-end-symbolic")!
            gtk_widget_add_css_class(b, "flat"); gtk_widget_add_css_class(b, "fold"); gtk_widget_set_valign(b, GTK_ALIGN_CENTER)
            ui_name(b, "\(open ? "Close" : "Open") \(name)")
            on(b, "clicked", change); return b
        }
        func automatic(_ setups: [SavedSetup], _ key: String) {
            guard !setups.isEmpty else { return }
            let open = openBackups.contains(key)
            let line = box(vertical: false, 4, [fold(open, "automatic backups") { [unowned self] in if open { openBackups.remove(key) } else { openBackups.insert(key) }; redraw() },
                                         label("Automatic backups (\(setups.count))", "dim-label")])
            gtk_widget_set_margin_start(line, inside ? 22 : 0); add(line)
            if open { setups.forEach(setup) }
        }
        if let live = store.live, store.liveCar == nil {
            add(label(store.suggested == nil ? "Connected, not named yet" : "Connected, please confirm", "caption-heading", "dim-label"))
            entry("network-wired-symbolic", "\(live.carName) now", .live)
        }
        for car in store.garage.cars {
            inside = true
            let setups = store.garage.setups[car.id] ?? [], connected = store.liveCar?.id == car.id
            let open = openCars[car.id] ?? (store.liveCar == nil || connected)
            let name = label(car.name, "heading"); ui_label_lines(name, 1)
            let names = box(0, [box(vertical: false, 6, [name] + (connected ? [dot("green", tip: "Last read car")] : [])), label(car.kind, "caption", "dim-label")])
            gtk_widget_set_hexpand(names, 1)
            let more = menu(nil, icon: "view-more-symbolic", [
                ("Rename car…", { [store] in store.prompt = .renameCar(car) }),
                ("Show in Files", { [store, win] in ui_show_folder(win, store.garage.folder(for: car, automatic: false).deletingLastPathComponent().path, 0) }),
                ("Move to Trash…", { [store] in store.trashing = car })])
            ui_name(more, "Options for \(car.name)")
            add(box(vertical: false, 4, [fold(open, car.name) { [unowned self] in openCars[car.id] = !open; redraw() }, names, more]))
            guard open else { continue }
            if connected { entry("network-wired-symbolic", "On the car now", .live) }
            setups.filter { !$0.automatic }.forEach(setup)
            if !connected, setups.isEmpty { let none = label("No saved setups yet", "caption", "dim-label"); gtk_widget_set_margin_start(none, 28); add(none) }
            automatic(setups.filter(\.automatic), car.id.uuidString)
        }
        inside = false
        if !store.garage.unsorted.isEmpty { add(label("Backups without a car", "caption-heading", "dim-label")); automatic(store.garage.unsorted, "unsorted") }
        if let o = store.opened { add(label("Opened file", "caption-heading", "dim-label")); entry("text-x-generic-symbolic", o.name, .setup(o.url)) }
    }
    private func redraw() { later { [weak self] in MainActor.assumeIsolated { self?.refresh() } } }

    // MARK: Settings

    private func makeBody() {
        ui_box_clear(body); updates = []
        guard let b = store.backup else {
            let t = label("Connect a car, then hold its pairing button while switching it on.\nThen press Read car.\nOr choose a saved setup on the left.", "dim-label", wrap: true); ui_label_center(t)
            let steps = button("Show the first steps") { [guide] in ui_window_present(guide) }; gtk_widget_set_halign(steps, GTK_ALIGN_CENTER)
            let middle = box(20, [t, steps]); gtk_widget_set_valign(middle, GTK_ALIGN_CENTER); gtk_widget_set_vexpand(middle, 1)
            ui_box_append(body, middle); return
        }
        let caption = label("", "caption", "dim-label", wrap: true)
        updates.append { [store] in
            let other = store.onLive ? !store.edits.isEmpty : store.live != nil
            ui_label_text(caption, "Graphs show the direction of each effect, not measured values." + (other ? " Dashed line: \(store.onLive ? "now on the car" : "connected car")." : ""))
        }
        func shapes() -> (GraphShape, GraphShape?) {
            MainActor.assumeIsolated { (GraphShape(store.drawn ?? b), (store.onLive ? (store.edits.isEmpty ? nil : store.live) : store.live).map(GraphShape.init)) }
        }
        let wheel = graph("Wheel movement over time", "Time") { let s = shapes(); return wheelLine(s.0, s.1) }
        let force = graph("Steering force", "Size of movement") { let s = shapes(); return forceLine(s.0, s.1, twoForces: b.model == .evo2) }
        let motor = graph("Motor speed over time", "Time") { let s = shapes(); return throttleLine(s.0, s.1) }
        updates.append { for g in [wheel, force, motor] { gtk_widget_queue_draw(g.area) } }
        let two = box(vertical: false, 10, [wheel.view, force.view]); ui_box_equal(two)
        let left = box(14, [group("Steering", b, two), group("Gyro", b, nil)]), right = group("Throttle", b, motor.view)
        let columns = box(vertical: false, 14, [left, right]); ui_box_equal(columns)
        let raw = label(b.blocks.keys.sorted().map { "\($0): \(b.blocks[$0]!)" }.joined(separator: "\n"), "monospace", "caption", wrap: true); ui_label_selectable(raw); gtk_widget_set_margin_top(raw, 6)
        let all = box(12, [header(b), caption, columns, ui_expander("Raw bytes", raw)]); ui_margin(all, 16)
        let scroll = ui_scroll(all, 1)!; gtk_widget_set_vexpand(scroll, 1)
        ui_box_append(body, scroll)
    }

    private func header(_ b: Backup) -> W {
        let line = box(vertical: false, 8)
        let same = store.garage.cars.filter { $0.kind == b.carName }
        if store.onLive {
            if let guess = store.suggested {
                ui_box_append(line, label("Is this \(guess.name)?", "title-2"))
                let yes = button("Yes", "suggested-action") { [store] in store.choose(guess) }; gtk_widget_set_valign(yes, GTK_ALIGN_CENTER); ui_box_append(line, yes)
            } else { ui_box_append(line, label(store.liveCar?.name ?? b.carName, "title-2")) }
            var items: [(String, Action)] = same.map { c in (c.name, { [store] in store.choose(c) }) }
            items.append(("New car…", { [store] in store.prompt = .newCar(thenSave: false) }))
            ui_box_append(line, menu(store.suggested != nil ? "No, another car" : store.liveCar == nil ? "Which car is this?" : "Change", items))
        } else {
            ui_box_append(line, label(store.viewed.map { $0.automatic ? "Automatic backup" : $0.name } ?? "", "title-2"))
            if let s = store.foreign {
                let m = menu("Add to my garage", same.map { c -> (String, Action) in (c.name, { [store] in store.add(s, to: c) }) })
                gtk_widget_set_sensitive(m, same.isEmpty ? 0 : 1)
                gtk_widget_set_tooltip_text(m, same.isEmpty ? "Read and name your own \(b.carName) first" : "Keeps this setup under one of your cars")
                ui_box_append(line, m)
            }
        }
        let place = store.onLive ? (store.liveStale ? "Settings before the write" : "Read from the car") : store.viewed.flatMap { store.garage.car(of: $0.url)?.name } ?? "Not in your garage"
        return box(3, [line, label([place, b.carName, b.date.formatted(date: .abbreviated, time: .shortened), b.evo2Version.map { "firmware \($0)" }].compactMap { $0 }.joined(separator: " · "), "dim-label", wrap: true)])
    }

    private func group(_ title: String, _ b: Backup, _ picture: W?) -> W {
        let rows = box(6, [picture].compactMap { $0 })
        gtk_widget_add_css_class(rows, "card"); gtk_widget_add_css_class(rows, "group")
        for f in b.fields where f.group == title { if let v = b.value(f) { ui_box_append(rows, row(b, f, v)) } }
        return box(6, [label(title, "heading"), rows])
    }

    private func row(_ b: Backup, _ f: Field, _ value: UInt8) -> W {
        let help = b.help(f), name = label(f.name, "dim-label")
        gtk_widget_set_tooltip_text(name, help?.what ?? f.name)
        let line = box(vertical: false, 6, [name])
        if let help {
            let i = ui_menu_button("ⓘ", nil, helpView(f.name, help))!
            ui_menu_plain(i)
            gtk_widget_add_css_class(i, "info"); gtk_widget_set_valign(i, GTK_ALIGN_CENTER); ui_name(i, "About \(f.name)")
            ui_box_append(line, i)
        }
        ui_box_append(line, gap())
        if store.editable, !f.locked { editor(f, value).forEach { ui_box_append(line, $0) } } else {
            if !store.onLive, let live = store.live, let g = live.fields.first(where: { $0.id == f.id }), let now = live.value(g), g.text(now) != f.text(value) {
                let l = label(g.text(now), "now"); gtk_widget_set_tooltip_text(l, "On the connected car"); ui_box_append(line, l)
            }
            ui_box_append(line, label(f.text(value), "heading"))
        }
        return line
    }

    private func editor(_ f: Field, _ old: UInt8) -> [W] {
        let mark = dot("orange", tip: "Was \(f.text(old))")
        updates.append { [store] in gtk_widget_set_visible(mark, store.edits[f.id] == nil ? 0 : 1) }
        func now() -> UInt8 { store.edits[f.id] ?? old }
        func put(_ v: UInt8) { if !syncing, v != now() { store.set(f, v) } }
        func number(_ r: ClosedRange<Int>, _ get: @escaping @MainActor () -> Int, _ set: @escaping @MainActor (Int) -> Void) -> [W] {
            let text = label("", "heading", "numeric"); ui_label_width(text, 4, 4, 1)
            func step(_ picture: String, _ by: Int, _ what: String) -> W {
                let s = gtk_button_new_from_icon_name(picture)!; gtk_widget_add_css_class(s, "step"); gtk_widget_set_valign(s, GTK_ALIGN_CENTER); ui_name(s, "\(what) \(f.name)")
                on(s, "clicked") { let v = get() + by; if r.contains(v) { set(v) } }
                updates.append { gtk_widget_set_sensitive(s, r.contains(get() + by) ? 1 : 0) }
                return s
            }
            let steps = box(vertical: false, 0, [step("list-remove-symbolic", -1, "Lower"), step("list-add-symbolic", 1, "Raise")]); gtk_widget_add_css_class(steps, "linked")
            updates.append { ui_label_text(text, f.text(now())) }
            guard r.count > 20 else { return [mark, text, steps] }
            let s = ui_scale(Double(r.lowerBound), Double(r.upperBound))!; gtk_widget_set_size_request(s, 130, -1); ui_name(s, f.name)
            updates.append { if Int(ui_scale_get(s).rounded()) != get() { ui_scale_set(s, Double(get())) } }
            on(s, "value-changed") { set(Int(ui_scale_get(s).rounded())) }
            return [mark, s, text, steps]
        }
        switch f.kind {
        case .choice(let choices) where choices.count > 12:
            return number(0...(choices.count - 1), { choices.firstIndex { $0.value == now() } ?? 0 }, { put(choices[$0].value) })
        case .choice(let choices):
            let values = (f.allows(old) ? [] : [old]) + choices.map(\.value), d = ui_choice()!
            if !f.allows(old) { ui_choice_add(d, f.text(old)) }
            choices.forEach { ui_choice_add(d, $0.name) }
            gtk_widget_set_valign(d, GTK_ALIGN_CENTER); ui_name(d, f.name)
            updates.append { if let i = values.firstIndex(of: now()), Int(ui_choice_get(d)) != i { ui_choice_set(d, Int32(i)) } }
            onChoice(d) { let i = Int(ui_choice_get(d)); if values.indices.contains(i) { put(values[i]) } }
            return [mark, d]
        case .range(let r): return number(Int(r.lowerBound)...Int(r.upperBound), { Int(now()) }, { put(UInt8($0)) })
        case .raw: return [label("\(old)", "heading")]
        }
    }

    private func helpView(_ name: String, _ h: SettingHelp) -> W {
        let all = box(8, [label(name, "heading")])
        func line(_ picture: String?, _ text: String?, _ css: String = "body") {
            guard let text else { return }
            let l = label(text, css, wrap: true); ui_label_width(l, 34, 38, 0)
            guard let picture else { ui_box_append(all, l); return }
            let i = icon(picture); gtk_widget_set_valign(i, GTK_ALIGN_START); gtk_widget_set_margin_top(i, 2)
            ui_box_append(all, box(vertical: false, 8, [i, l]))
        }
        line(nil, h.what); line("go-down-symbolic", h.lower); line("go-up-symbolic", h.higher); line("dialog-information-symbolic", h.tip)
        line(nil, h.standard.map { "Kyosho's default: \($0)" }, "dim-label")
        ui_margin(all, 8); return all
    }

    private func makeFooter() {
        ui_box_clear(footer)
        let text = label("", "dim-label"); ui_box_append(footer, text); ui_box_append(footer, gap())
        gtk_widget_set_visible(footer, 1)
        func add(_ b: W, _ enabled: Bool) { gtk_widget_set_sensitive(b, enabled && !store.busy ? 1 : 0); ui_box_append(footer, b) }
        if store.editable {
            ui_label_text(text, store.suggested != nil ? "Confirm the car above before saving or writing" : store.edits.isEmpty ? "No changes" : "Changes: \(store.edits.count)")
            add(button("Factory settings…", tip: "Fills in Kyosho's default values for you to check. Nothing is written yet.") { [store] in store.fillFactory() }, true)
            add(button("Undo changes") { [store] in store.edits = [:]; store.notice = nil }, !store.edits.isEmpty)
            add(button("Write to car…") { [store] in store.confirming = true }, !store.edits.isEmpty && !store.port.isEmpty && store.suggested == nil)
        } else if let s = store.viewed, store.live != nil {
            ui_label_text(text, "Orange shows what the connected car has now.")
            add(button("Use on connected car…", tip: "Fills in the changes for you to check. Nothing is written yet.") { [store] in store.useOnCar(s) }, !store.liveStale)
        } else { gtk_widget_set_visible(footer, 0) }
    }

    // MARK: Questions

    private func ask(_ title: String, _ text: String, _ extra: W?, answers: [(id: String, text: String, style: Int32)], main: String?, _ done: @escaping @MainActor (String) -> Void) -> Raw {
        let d = ui_dialog(title, text, extra)!
        for a in answers { ui_dialog_answer(d, a.id, a.text, a.style) }
        ui_dialog_default(d, main, answers[0].id)
        onArg(d, "response") { r in done(String(cString: r!.assumingMemoryBound(to: CChar.self))) }
        ui_dialog_show(d, win)
        return d
    }

    private func showQuestions() {
        if store.prompt?.id != promptShown { promptShown = store.prompt?.id; if let p = store.prompt { askName(p) } }
        if store.confirming != confirmShown { confirmShown = store.confirming; if confirmShown { askWrite() } }
        if store.trashing?.id != trashShown {
            trashShown = store.trashing?.id
            if let car = store.trashing {
                _ = ask("Move \(car.name) to the Trash?", "All its saved setups and automatic backups go with it.", nil, answers: [("no", "Cancel", 0), ("yes", "Move to Trash", 2)], main: nil) { [store] a in
                    store.trashing = nil; if a == "yes" { store.trash(car) }
                }
            }
        }
    }

    private func askName(_ p: Prompt) {
        var title = "", name = "", hint = "For example: RCP big track", old = 0, note = ""
        switch p {
        case .newCar: title = "Name this car"; hint = "For example: AWD blue"; old = store.backup.map { store.garage.matchingUnsorted($0).count } ?? 0
        case .renameCar(let c): title = "Rename car"; name = c.name
        case .saveSetup(_, let car, let live): title = "Save setup for \(car.name)"; if live, !store.edits.isEmpty { note = "This saves what is on the car now, without your unwritten changes." }
        case .renameSetup(let s): title = "Rename setup"; name = s.name
        }
        let entry = ui_entry(name, hint)!; ui_name(entry, title)
        let extra = box(12, [entry]), check = old > 0 ? ui_check("Also move its \(old) automatic backups here", 1) : nil
        if let check { ui_box_append(extra, check) }
        func trimmed() -> String { String(cString: ui_entry_get(entry)).trimmingCharacters(in: .whitespacesAndNewlines) }
        let d = ask(title, note, extra, answers: [("cancel", "Cancel", 0), ("save", "Save", 1)], main: "save") { [store] a in
            let n = trimmed(), include = check.map { ui_check_get($0) != 0 } ?? true
            if a == "save", !n.isEmpty { store.finish(p, n, includeOld: include) } else { store.prompt = nil }
        }
        ui_dialog_enable(d, "save", trimmed().isEmpty ? 0 : 1)
        on(entry, "changed") { ui_dialog_enable(d, "save", trimmed().isEmpty ? 0 : 1) }
        gtk_widget_grab_focus(entry)
    }

    private func askWrite() {
        let grid = gtk_grid_new()!; ui_grid_gaps(grid, 18, 6)
        for (y, c) in store.changes.enumerated() {
            for (x, l) in [label("\(c.field.group): \(c.field.name)"), label(c.field.text(c.old), "dim-label"), label("→"), label(c.field.text(c.new), "heading")].enumerated() { ui_grid_put(grid, l, Int32(x), Int32(y)) }
        }
        let scroll = ui_scroll(grid, 0)!; ui_scroll_fit(scroll, 320)
        let d = ask("Write these changes to \(store.liveCar?.name ?? "the car")?",
                    "The current settings are backed up first, and the car is read again afterwards. Keep the car on and the cable still. Writing with an adapter not made by Kyosho could damage the car's board.",
                    scroll, answers: [("cancel", "Cancel", 0), ("write", "Write to car", 1)], main: nil) { [store] a in
            store.confirming = false; if a == "write" { store.write() }
        }
        ui_dialog_wide(d)
    }

    /// Shown until the user accepts it once. Closing it any other way quits.
    func askRisk(_ accepted: @escaping Action) {
        let text = box(12, [richText("This is a hobby project. It is not made or approved by Kyosho."),
            richText("**Reading** a car changes nothing on it. **Writing** with an adapter not made by Kyosho could damage the car's board. Wrong wiring could damage the car, the adapter or your computer. Which adapter you use is your choice."),
            richText("You use it at your own risk, without any warranty.")])
        _ = ask("Before you start", "", text, answers: [("quit", "Quit", 0), ("ok", "I understand", 1)], main: "ok") { [app] a in
            if a == "ok" { accepted() } else if let app { ui_app_quit(app) }
        }
    }
}
