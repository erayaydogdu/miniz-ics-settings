import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

enum Selection: Hashable { case live, setup(URL) }

enum Prompt: Identifiable {
    case newCar(thenSave: Bool), renameCar(Car), renameSetup(SavedSetup)
    case saveSetup(Backup, Car, fromLive: Bool)
    var id: String {
        switch self {
        case .newCar: "newCar"
        case .renameCar(let c): "car\(c.id)"
        case .saveSetup: "save"
        case .renameSetup(let s): s.url.path
        }
    }
}

@MainActor final class Store: ObservableObject {
    @Published var ports: [Adapter] = []
    @Published var port = ""
    @Published var live: Backup?          // last reading of the connected car
    @Published var liveStale = false      // the car's settings are unknown after a failed check
    @Published var liveCar: Car?
    @Published var garage: Garage
    @Published var opened: SavedSetup?    // a file from outside the garage
    @Published var selection: Selection?
    @Published var edits = Edits()
    @Published var error: String?
    @Published var notice: String?
    @Published var busy = false
    @Published var confirming = false
    @Published var prompt: Prompt?
    @Published var trashing: Car?

    init(garage: Garage = Garage()) { self.garage = garage }

    var allSetups: [SavedSetup] { garage.setups.values.flatMap { $0 } + garage.unsorted + [opened].compactMap { $0 } }
    var viewed: SavedSetup? {
        guard case .setup(let url) = selection else { return nil }
        return allSetups.first { $0.url == url }
    }
    /// A guess at which saved car is connected, until the user confirms it. Nothing is saved or written before that.
    var suggested: Car? { liveCar == nil ? live.flatMap(garage.match) : nil }
    var onLive: Bool { selection == .live && live != nil }
    var backup: Backup? { onLive ? live : viewed?.backup }
    var editable: Bool { onLive && !liveStale && live?.writable == true }
    var changes: [(field: Field, old: UInt8, new: UInt8)] {
        guard let live else { return [] }
        return live.fields.compactMap { f in
            guard let new = edits[f.id], let old = live.value(f) else { return nil }
            return (f, old, new)
        }
    }
    /// The setup as drawn: the car with pending changes, or the saved setup.
    var drawn: Backup? { onLive ? (edits.isEmpty ? live : (try? live?.applying(edits)) ?? live) : viewed?.backup }
    func set(_ f: Field, _ v: UInt8) { edits[f.id] = v == live?.value(f) ? nil : v; notice = nil }

    func refreshPorts() {
        let found = adapterPorts()
        if found != ports { ports = found }
        if !found.contains(where: { $0.path == port }) { port = found.first?.path ?? "" }
    }
    private func attempt(_ work: () throws -> Void) {
        do { try work(); error = nil } catch { self.error = error.localizedDescription }
    }
    func showLive(_ b: Backup) {
        if liveStale || live?.blocks != b.blocks { liveCar = nil }   // anything new: ask again which car it is
        live = b; liveStale = false; edits = [:]; selection = .live
    }
    func read() {
        busy = true; error = nil; notice = nil
        let port = self.port
        Task {
            let result = await Task.detached { Result { try readAnyCar(port: port) } }.value
            busy = false
            switch result {
            case .success(let b): showLive(b)
            case .failure(let e): error = e.localizedDescription
            }
        }
    }
    func write() {
        guard let shown = live, editable, suggested == nil, !edits.isEmpty else { return }
        busy = true; error = nil; notice = nil
        let (edits, port, car) = (self.edits, self.port, liveCar)
        let folder = garage.folder(for: car, automatic: true)
        Task {
            let result = await Task.detached {
                Result { try writeCar(shown: shown, edits: edits, port: port) { try Garage.automaticBackup($0, in: folder) } }
            }.value
            busy = false
            garage.reload()
            switch result {
            case .success(.verified(let b)):
                showLive(b); liveCar = car; notice = "Written. The car was read again and the settings match."
            case .success(.different(let b)):
                showLive(b); liveCar = car
                error = "The write did not fully work. These are the settings now on the car. Your earlier settings are in Automatic backups."
            case .success(.unknown(let why)):
                liveStale = true; self.edits = [:]
                error = "The car could not be checked after writing, so its settings are unknown. \(why) Switch it off and on again, as before the first read, and press Read car."
            case .failure(let e): error = e.localizedDescription
            }
        }
    }
    func useOnCar(_ s: SavedSetup) {
        guard let live else { return }
        attempt {
            edits = try live.edits(toMatch: s.backup); selection = .live
            notice = edits.isEmpty ? "The car already has these settings." : "Filled in from \(s.name). Check the changes, then press Write to car."
        }
    }
    func choose(_ c: Car) {
        guard let live else { return }
        attempt { try garage.learn(c, from: live); liveCar = garage.cars.first { $0.id == c.id } }
    }
    func fillFactory() {
        guard let live, editable else { return }
        attempt {
            edits = try live.factoryEdits()
            let radio = live.model == .evo2 ? " Reverse timing is left as it is, because Kyosho's value depends on the radio." : ""
            notice = (edits.isEmpty ? "The car already has Kyosho's default settings." : "Filled in Kyosho's defaults. Check the changes, then press Write to car.") + radio
        }
    }
    func open(_ url: URL) {
        attempt { opened = SavedSetup(url: url, backup: try Backup.decode(Data(contentsOf: url)), automatic: false); selection = .setup(url); notice = nil }
    }
    func openPanel() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]
        if p.runModal() == .OK, let url = p.url { open(url) }
    }
    /// A file from outside the garage, for example from another racer.
    var foreign: SavedSetup? { viewed.flatMap { v in v.url == opened?.url && garage.car(of: v.url) == nil ? v : nil } }
    func add(_ s: SavedSetup, to car: Car) {
        attempt {
            guard s.backup.carName == car.kind else { throw ICSError.wrongCar(s.backup.carName) }
            let url = try garage.save(s.backup, name: s.name, car: car)
            opened = nil; selection = .setup(url)
            notice = "Added \(url.deletingPathExtension().lastPathComponent) to \(car.name)."
        }
    }
    var exportName: String { viewed.map { $0.automatic ? "\($0.backup.carName) backup" : $0.name } ?? liveCar.map { "\($0.name) setup" } ?? "\(backup?.carName ?? "") setup" }
    func export(to url: URL) { attempt { try backup?.encoded().write(to: url, options: .atomic); notice = "Exported \(url.lastPathComponent)." } }
    func exportPanel() {
        guard backup != nil else { return }
        let p = NSSavePanel(); p.allowedContentTypes = [.json]; p.nameFieldStringValue = Garage.safe(exportName) + ".json"
        if onLive, !edits.isEmpty { p.message = "This exports what is on the car now, without your unwritten changes." }
        if p.runModal() == .OK, let url = p.url { export(to: url) }
    }
    var carForSaving: Car? { onLive ? liveCar : viewed.flatMap { garage.car(of: $0.url) } ?? backup.flatMap(garage.match) }
    func saveSetup() {
        guard let backup else { return }
        if let car = carForSaving { prompt = .saveSetup(backup, car, fromLive: onLive) }
        else { prompt = .newCar(thenSave: true) }
    }

    func finish(_ p: Prompt, _ name: String, includeOld: Bool) {
        prompt = nil
        attempt {
            switch p {
            case .newCar(let thenSave):
                guard let b = backup else { return }
                let fromLive = onLive
                let old = includeOld ? garage.matchingUnsorted(b) : []
                let car = try garage.addCar(name, for: b)
                if !old.isEmpty { try garage.move(old, to: car) }
                if live?.idBlock == b.idBlock, live?.carName == b.carName { liveCar = car }
                if viewed == nil && !onLive { selection = live == nil ? nil : .live }
                // Moving the selected backup invalidates its URL and can switch selection to the live car.
                if thenSave {
                    DispatchQueue.main.async { self.prompt = .saveSetup(b, car, fromLive: fromLive) }
                }
            case .renameCar(let c):
                let inside = viewed.flatMap { garage.car(of: $0.url) } == c
                try garage.rename(c, to: name)
                if liveCar?.id == c.id { liveCar = garage.cars.first { $0.id == c.id } }
                if inside { selection = live == nil ? nil : .live }
            case .saveSetup(let b, let car, _):
                let url = try garage.save(b, name: name, car: car)
                notice = "Saved \(url.deletingPathExtension().lastPathComponent) under \(car.name)."
            case .renameSetup(let s):
                let url = try garage.rename(s, to: name)
                if selection == .setup(s.url) { selection = .setup(url) }
            }
        }
    }
    func move(_ s: SavedSetup, to car: Car) { attempt { try garage.move([s], to: car); selection = live == nil ? nil : .live } }
    func trash(_ s: SavedSetup) { attempt { try garage.trash(s); if selection == .setup(s.url) { selection = live == nil ? nil : .live } } }
    func trash(_ c: Car) { attempt { try garage.trash(c); if liveCar?.id == c.id { liveCar = nil }; if viewed == nil { selection = live == nil ? nil : .live } } }
}

struct ContentView: View {
    @ObservedObject var store: Store
    var body: some View {
        NavigationSplitView {
            Sidebar(store: store).navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
        } detail: { DetailView(store: store).frame(minWidth: 900, maxWidth: .infinity, minHeight: 500, maxHeight: .infinity) }   // content never decides the window size
            .frame(minWidth: 1180, minHeight: 760)
            .sheet(isPresented: $store.confirming) { ConfirmView(store: store) }
            .sheet(item: $store.prompt) { NameSheet(store: store, prompt: $0) }
            .alert("Move \(store.trashing?.name ?? "this car") to the Trash?", isPresented: Binding(get: { store.trashing != nil }, set: { if !$0 { store.trashing = nil } })) {
                Button("Move to Trash", role: .destructive) { if let c = store.trashing { store.trash(c) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("All its saved setups and automatic backups go with it.") }
    }
}

struct Sidebar: View {
    @ObservedObject var store: Store
    @State private var opened: [UUID: Bool] = [:]      // cars the user opened or closed

    var body: some View {
        List(selection: $store.selection) {
            if let live = store.live, store.liveCar == nil {
                Section(store.suggested == nil ? "Connected, not named yet" : "Connected, please confirm") { onCar("\(live.carName) now") }
            }
            ForEach(store.garage.cars) { car in
                let list = store.garage.setups[car.id] ?? [], connected = store.liveCar?.id == car.id
                Section(isExpanded: Binding(get: { opened[car.id] ?? (store.liveCar == nil || connected) }, set: { opened[car.id] = $0 })) {
                    if connected { onCar("On the car now") }
                    ForEach(list.filter { !$0.automatic }) { row($0) }
                    if !connected, list.isEmpty { Text("No saved setups yet").font(.caption).foregroundStyle(.secondary) }
                    automatic(list.filter(\.automatic))
                } header: { header(car, connected: connected) }
            }
            if !store.garage.unsorted.isEmpty { Section("Backups without a car") { automatic(store.garage.unsorted) } }
            if let o = store.opened { Section("Opened file") { Label(o.name, systemImage: "doc").tag(Selection.setup(o.url)) } }
        }.id(layout)      // a fresh list when rows move between cars: moving them left old rows on top of others
            .listStyle(.sidebar).disabled(store.busy)
            .onChange(of: store.liveCar?.id) { _, id in if let id { opened[id] = true } }
            .safeAreaInset(edge: .bottom) {
                Button("Open file…") { store.openPanel() }.disabled(store.busy).padding(10).frame(maxWidth: .infinity, alignment: .leading)
            }
    }
    private var layout: [String] { [store.live == nil ? "" : "live", store.liveCar?.id.uuidString ?? ""] + store.garage.cars.map(\.id.uuidString) }
    private func onCar(_ text: String) -> some View {
        Label(text, systemImage: "cable.connector").fontWeight(.medium).tag(Selection.live)
    }
    private func header(_ car: Car, connected: Bool) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Text(car.name).font(.headline).foregroundStyle(.primary)
                    if connected { Circle().fill(.green).frame(width: 7, height: 7).help("Last read car").accessibilityLabel("Last read car") }
                }
                Text(car.kind).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Menu { carMenu(car) } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Options for \(car.name)")
        }.padding(.vertical, 3).contextMenu { carMenu(car) }
    }
    @ViewBuilder private func carMenu(_ car: Car) -> some View {
        Button("Rename car…") { store.prompt = .renameCar(car) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.garage.folder(for: car, automatic: false).deletingLastPathComponent()]) }
        Button("Move to Trash…", role: .destructive) { store.trashing = car }
    }
    @ViewBuilder private func automatic(_ list: [SavedSetup]) -> some View {
        if !list.isEmpty { DisclosureGroup("Automatic backups (\(list.count))") { ForEach(list) { row($0) } } }
    }
    private func row(_ s: SavedSetup) -> some View {
        SwiftUI.Group {
            if s.automatic { Label(s.backup.date.formatted(date: .abbreviated, time: .shortened), systemImage: "clock") }
            else { Label(s.name, systemImage: "slider.horizontal.3") }
        }.tag(Selection.setup(s.url)).help(s.automatic ? "\(s.backup.carName), saved before a write" : s.backup.date.formatted())
            .contextMenu {
                if !s.automatic { Button("Rename…") { store.prompt = .renameSetup(s) } }
                let cars = store.garage.cars.filter { $0.kind == s.backup.carName && $0.id != store.garage.car(of: s.url)?.id }
                if !cars.isEmpty { Menu("Move to") { ForEach(cars) { c in Button(c.name) { store.move(s, to: c) } } } }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([s.url]) }
                Button("Move to Trash", role: .destructive) { store.trash(s) }
            }
    }
}

struct DetailView: View {
    @ObservedObject var store: Store
    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(store.port.isEmpty ? Color.orange : .green).frame(width: 9, height: 9)
                if store.ports.count > 1 {
                    Picker("Adapter", selection: $store.port) { ForEach(store.ports) { Text($0.name).tag($0.path) } }.labelsHidden().frame(maxWidth: 260)
                } else { Text(store.port.isEmpty ? "Plug in the USB adapter" : "Adapter connected").font(.callout).foregroundStyle(.secondary).help(store.ports.first?.name ?? "") }
                Spacer()
                HelpButton(title: "Help")
                Button("Export…") { store.exportPanel() }.disabled(store.backup == nil).help("Saves this setup as a file to share with others")
                Button("Save setup…") { store.saveSetup() }.disabled(store.backup == nil || store.foreign != nil || (store.onLive && store.suggested != nil)).help("Saves these settings under a name in your garage")
                Button(store.busy ? "Working…" : "Read car") { store.read() }.buttonStyle(.borderedProminent).disabled(store.port.isEmpty)
            }.disabled(store.busy)
            if let error = store.error {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).lineLimit(5).layoutPriority(1).help(error)
            }
            if let notice = store.notice { Label(notice, systemImage: "checkmark.circle.fill").foregroundStyle(.green).lineLimit(5).layoutPriority(1) }
            Divider()
            if let b = store.backup { SettingsView(store: store, b: b) } else {
                Text("Connect a car, then hold its pairing button while switching it on.\nThen press Read car.\nOr choose a saved setup on the left.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) { HelpButton(title: "Show the first steps").padding(.bottom, 24) }
            }
            if store.editable {
                Divider()
                HStack {
                    Text(store.suggested != nil ? "Confirm the car above before saving or writing" : store.edits.isEmpty ? "No changes" : "Changes: \(store.edits.count)").foregroundStyle(.secondary)
                    Spacer()
                    Button("Factory settings…") { store.fillFactory() }.help("Fills in Kyosho's default values for you to check. Nothing is written yet.")
                    Button("Undo changes") { store.edits = [:]; store.notice = nil }.disabled(store.edits.isEmpty)
                    Button("Write to car…") { store.confirming = true }.disabled(store.edits.isEmpty || store.port.isEmpty || store.suggested != nil)
                }.disabled(store.busy)
            } else if let s = store.viewed, store.live != nil {
                Divider()
                HStack {
                    Text("Orange shows what the connected car has now.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Use on connected car…") { store.useOnCar(s) }.disabled(store.busy || store.liveStale).help("Fills in the changes for you to check. Nothing is written yet.")
                }
            }
        }.padding(16)
            .onAppear { store.refreshPorts() }
            .onReceive(timer) { _ in if !store.busy { store.refreshPorts() } }
    }
}

struct HelpButton: View {
    @Environment(\.openWindow) private var openWindow
    let title: String
    var body: some View { Button(title) { openWindow(id: "help") } }
}

struct SettingsView: View {
    @ObservedObject var store: Store
    let b: Backup

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                let shown = GraphShape(store.drawn ?? b)
                let other = (store.onLive ? (store.edits.isEmpty ? nil : store.live) : store.live).map(GraphShape.init)
                Text("Graphs show the direction of each effect, not measured values." + (other == nil ? "" : " Dashed line: \(store.onLive ? "now on the car" : "connected car")."))
                    .font(.caption).foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        group("Steering") { SteeringGraphs(shown: shown, other: other, hasTwoForces: b.model == .evo2) }
                        group("Gyro") { EmptyView() }
                    }
                    group("Throttle") { ThrottleGraph(shown: shown, other: other) }
                }
                DisclosureGroup("Raw bytes") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(b.blocks.keys.sorted(), id: \.self) { Text("\($0): \(b.blocks[$0]!)") }
                    }.font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func group(_ title: String, @ViewBuilder graph: () -> some View) -> some View {
        GroupBox {
            VStack(spacing: 7) {
                graph().padding(.bottom, 5)
                ForEach(b.fields.filter { $0.group == title }) { f in
                    if let v = b.value(f) { SettingRow(store: store, b: b, field: f, value: v) }
                }
            }.padding(5)
        } label: { Text(title).font(.headline) }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            if store.onLive {
                HStack {
                    if let guess = store.suggested {
                        Text("Is this \(guess.name)?").font(.title2.bold())
                        Button("Yes") { store.choose(guess) }.buttonStyle(.borderedProminent).disabled(store.busy)
                    } else { Text(store.liveCar?.name ?? b.carName).font(.title2.bold()) }
                    Menu(store.suggested != nil ? "No, another car" : store.liveCar == nil ? "Which car is this?" : "Change") {
                        ForEach(store.garage.cars.filter { $0.kind == b.carName }) { c in Button(c.name) { store.choose(c) } }
                        Divider()
                        Button("New car…") { store.prompt = .newCar(thenSave: false) }
                    }.fixedSize().disabled(store.busy)
                }
            } else {
                HStack {
                    Text(store.viewed.map { $0.automatic ? "Automatic backup" : $0.name } ?? "").font(.title2.bold())
                    if let s = store.foreign {
                        let cars = store.garage.cars.filter { $0.kind == b.carName }
                        Menu("Add to my garage") { ForEach(cars) { c in Button(c.name) { store.add(s, to: c) } } }
                            .fixedSize().disabled(cars.isEmpty || store.busy).help(cars.isEmpty ? "Read and name your own \(b.carName) first" : "Keeps this setup under one of your cars")
                    }
                }
            }
            Text([store.onLive ? (store.liveStale ? "Settings before the write" : "Read from the car") : store.viewed.flatMap { store.garage.car(of: $0.url)?.name } ?? "Not in your garage",
                  b.carName, b.date.formatted(date: .abbreviated, time: .shortened), b.evo2Version.map { "firmware \($0)" }].compactMap { $0 }.joined(separator: " · "))
                .foregroundStyle(.secondary)
        }
    }
}

struct SettingRow: View {
    @ObservedObject var store: Store
    let b: Backup, field: Field, value: UInt8
    @State private var showing = false

    var body: some View {
        let help = b.help(field)
        HStack(spacing: 5) {
            Text(field.name).foregroundStyle(.secondary).lineLimit(1).help(help?.what ?? field.name)
            if let help {
                Button { showing = true } label: { Image(systemName: "info.circle") }.buttonStyle(.plain).foregroundStyle(.tertiary)
                    .accessibilityLabel("About \(field.name)")
                    .popover(isPresented: $showing, arrowEdge: .trailing) { HelpView(name: field.name, help: help) }
            }
            Spacer(minLength: 6)
            if store.editable, !field.locked {
                FieldEditor(field: field, old: value, value: Binding(get: { store.edits[field.id] ?? value }, set: { store.set(field, $0) })).disabled(store.busy)
            } else {
                if !store.onLive, let live = store.live, let f = live.fields.first(where: { $0.id == field.id }), let now = live.value(f), f.text(now) != field.text(value) {
                    Text(f.text(now)).font(.caption).foregroundStyle(.orange).help("On the connected car")
                }
                Text(field.text(value)).bold()
            }
        }
    }
}

struct HelpView: View {
    let name: String, help: SettingHelp
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.headline)
            Text(help.what)
            if let l = help.lower { Label(l, systemImage: "arrow.down") }
            if let h = help.higher { Label(h, systemImage: "arrow.up") }
            if let t = help.tip { Label(t, systemImage: "lightbulb") }
            if let s = help.standard { Text("Kyosho's default: \(s)").font(.callout).foregroundStyle(.secondary) }
        }.fixedSize(horizontal: false, vertical: true).frame(width: 300, alignment: .leading).padding(14)
    }
}

struct FieldEditor: View {
    let field: Field, old: UInt8
    @Binding var value: UInt8
    var body: some View {
        HStack(spacing: 6) {
            if value != old { Circle().fill(.orange).frame(width: 7, height: 7).help("Was \(field.text(old))") }
            switch field.kind {
            case .choice(let choices) where choices.count > 12:
                let at = Binding(get: { choices.firstIndex { $0.value == value } ?? 0 }, set: { value = choices[$0].value })
                number(at, 0...(choices.count - 1), text: field.text(value))
            case .choice(let choices):
                Picker(field.name, selection: $value) {
                    if !field.allows(old) { Text(field.text(old)).tag(old) }
                    ForEach(choices, id: \.value) { Text($0.name).tag($0.value) }
                }.labelsHidden().fixedSize()
            case .range(let r):
                number(Binding(get: { Int(value) }, set: { value = UInt8($0) }), Int(r.lowerBound)...Int(r.upperBound), text: "\(value)")
            case .raw: Text("\(value)").bold()
            }
        }
    }
    @ViewBuilder private func number(_ v: Binding<Int>, _ r: ClosedRange<Int>, text: String) -> some View {
        if r.count > 20 {
            Slider(value: Binding(get: { Double(v.wrappedValue) }, set: { v.wrappedValue = Int($0.rounded()) }),
                   in: Double(r.lowerBound)...Double(r.upperBound)).frame(width: 110)
        }
        Text(text).bold().monospacedDigit().frame(minWidth: 26, alignment: .trailing)
        Stepper(field.name, value: v, in: r).labelsHidden()
    }
}

struct NameSheet: View {
    @ObservedObject var store: Store
    let prompt: Prompt
    @State private var name = ""
    @State private var includeOld = true

    private var title: String {
        switch prompt {
        case .newCar: "Name this car"
        case .renameCar: "Rename car"
        case .saveSetup(_, let car, _): "Save setup for \(car.name)"
        case .renameSetup: "Rename setup"
        }
    }
    var body: some View {
        let old: Int = { if case .newCar = prompt, let b = store.backup { return store.garage.matchingUnsorted(b).count }; return 0 }()
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            TextField(title, text: $name, prompt: Text({ if case .newCar = prompt { "For example: AWD blue" } else { "For example: RCP big track" } }())).onSubmit(done)
            if old > 0 { Toggle("Also move its \(old) automatic backups here", isOn: $includeOld) }
            if case .saveSetup(_, _, true) = prompt, !store.edits.isEmpty {
                Text("This saves what is on the car now, without your unwritten changes.").font(.callout).foregroundStyle(.secondary)
            }
            HStack { Spacer()
                Button("Cancel") { store.prompt = nil }.keyboardShortcut(.cancelAction)
                Button("Save", action: done).keyboardShortcut(.defaultAction).disabled(trimmed.isEmpty)
            }
        }.padding(20).frame(width: 380).onAppear {
            if case .renameCar(let c) = prompt { name = c.name }
            if case .renameSetup(let s) = prompt { name = s.name }
        }
    }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func done() { if !trimmed.isEmpty { store.finish(prompt, trimmed, includeOld: includeOld) } }
}

struct ConfirmView: View {
    @ObservedObject var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Write these changes to \(store.liveCar?.name ?? "the car")?").font(.headline)
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                    ForEach(store.changes, id: \.field.id) { c in
                        GridRow {
                            Text("\(c.field.group): \(c.field.name)")
                            Text(c.field.text(c.old)).foregroundStyle(.secondary)
                            Image(systemName: "arrow.right")
                            Text(c.field.text(c.new)).bold()
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: min(320, CGFloat(store.changes.count) * 24))
            Text("The current settings are backed up first, and the car is read again afterwards. Keep the car on and the cable still. Writing with an adapter not made by Kyosho could damage the car's board.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack { Spacer()
                Button("Cancel") { store.confirming = false }.keyboardShortcut(.cancelAction)
                Button("Write to car") { store.confirming = false; store.write() }.buttonStyle(.borderedProminent)
            }
        }.padding(20).frame(width: 460)
    }
}
