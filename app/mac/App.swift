import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class Store: ObservableObject {
    @Published var model = Model.ve
    @Published var ports: [String] = []
    @Published var port = ""
    @Published var backup: Backup?
    @Published var source = ""
    @Published var error: String?
    @Published var busy = false
    @Published var isCar = false          // shown values came from the car, so they can be edited
    @Published var edits = Edits()
    @Published var notice: String?
    @Published var confirming = false

    static let backupFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Mini-Z Settings/Backups", isDirectory: true)
    var editable: Bool { isCar && backup?.writable == true }
    var changes: [(field: Field, old: UInt8, new: UInt8)] {
        guard let backup else { return [] }
        return backup.fields.compactMap { f in
            guard let new = edits[f.id], let old = backup.value(f) else { return nil }
            return (f, old, new)
        }
    }
    func set(_ f: Field, _ v: UInt8) { edits[f.id] = v == backup?.value(f) ? nil : v; notice = nil }
    private func show(_ b: Backup, _ text: String, car: Bool) { backup = b; source = text; isCar = car; edits = [:] }

    nonisolated static func autoBackup(_ b: Backup) throws {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mini-Z Settings/Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmmss"
        try b.encoded().write(to: folder.appendingPathComponent("before-write_\(f.string(from: Date())).json"), options: .withoutOverwriting)
    }
    func write() {
        guard let shown = backup, editable, !edits.isEmpty else { return }
        busy = true; error = nil; notice = nil
        let (edits, port) = (self.edits, self.port)
        Task {
            let result = await Task.detached {
                Result { try writeCar(shown: shown, edits: edits, port: port, saveBackup: Store.autoBackup) }
            }.value
            busy = false
            switch result {
            case .success(.verified(let b)):
                show(b, "Read from the car", car: true); notice = "Written. The car was read again and the settings match."
            case .success(.different(let b)):
                show(b, "Read from the car", car: true)
                error = "The write did not fully work. These are the settings now on the car. Your earlier settings are in the automatic backups."
            case .success(.unknown(let why)):
                isCar = false; self.edits = [:]; source = "Settings before the write"
                error = "The car could not be checked after writing, so its settings are unknown. \(why) Restart it in setup mode and press Read car."
            case .failure(let e): error = e.localizedDescription
            }
        }
    }
    func restorePanel() {
        guard let backup else { return }
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json]
        p.message = "Choose a backup. Its settings are filled in for you to check. Nothing is written yet."
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            edits = try backup.edits(toMatch: Backup.decode(Data(contentsOf: url))); error = nil
            notice = edits.isEmpty ? "The car already has the settings in this backup." : "Filled in from \(url.lastPathComponent). Check the changes, then press Write to car."
        } catch { self.error = error.localizedDescription }
    }
    func showBackups() {
        try? FileManager.default.createDirectory(at: Self.backupFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.backupFolder)
    }

    func refreshPorts() {
        let found = adapterPorts()
        if found != ports { ports = found }
        if !found.contains(port) { port = found.first ?? "" }
    }
    func read() {
        busy = true; error = nil; notice = nil
        let (model, port) = (self.model, self.port)
        Task {
            let result = await Task.detached { Result { try readCar(model, port: port) } }.value
            busy = false
            switch result {
            case .success(let b): show(b, "Read from the car", car: true)
            case .failure(let e): error = e.localizedDescription
            }
        }
    }
    func load(_ url: URL) {
        do {
            let b = try Backup.decode(Data(contentsOf: url))
            show(b, "Backup: \(url.lastPathComponent)", car: false); model = b.model; error = nil; notice = nil
        } catch { self.error = error.localizedDescription }
    }
    func openPanel() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json]
        if p.runModal() == .OK, let url = p.url { load(url) }
    }
    func savePanel() {
        guard let backup else { return }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmm"
        let p = NSSavePanel()
        p.allowedContentTypes = [.json]
        p.nameFieldStringValue = "\(backup.carName.components(separatedBy: " (")[0].replacingOccurrences(of: " ", with: "-"))_\(f.string(from: backup.date)).json"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try backup.encoded().write(to: url, options: .atomic); notice = "Saved \(url.lastPathComponent)" }
        catch { self.error = "Could not save: \(error.localizedDescription)" }
    }
}

struct ContentView: View {
    @ObservedObject var store: Store
    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Picker("Car", selection: $store.model) {
                    ForEach(Model.allCases) { Text($0.title).tag($0) }
                }.frame(maxWidth: 270)
                Spacer()
                Button("Open backup…") { store.openPanel() }
                Button("Save backup…") { store.savePanel() }.disabled(store.backup == nil)
                Button(store.busy ? "Reading…" : "Read car") { store.read() }
                    .buttonStyle(.borderedProminent).disabled(store.port.isEmpty)
            }.disabled(store.busy)
            HStack {
                Circle().fill(store.port.isEmpty ? Color.orange : .green).frame(width: 9, height: 9)
                if store.ports.count > 1 {
                    Picker("Adapter", selection: $store.port) { ForEach(store.ports, id: \.self) { Text($0) } }
                        .frame(maxWidth: 330).disabled(store.busy)
                } else {
                    Text(store.port.isEmpty ? "Plug in the USB adapter" : "Adapter: \(store.port)")
                }
                Spacer()
            }.font(.callout).foregroundStyle(.secondary)
            if let error = store.error {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let notice = store.notice { Label(notice, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            Divider()
            if let b = store.backup { settings(b) } else {
                Text("Put the car in setup mode, then press Read car.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if store.editable {
                Divider()
                HStack {
                    Button("Restore from backup…") { store.restorePanel() }
                    Button("Automatic backups") { store.showBackups() }
                    Spacer()
                    Text(store.edits.isEmpty ? "No changes" : "Changes: \(store.edits.count)").foregroundStyle(.secondary)
                    Button("Undo changes") { store.edits = [:]; store.notice = nil }.disabled(store.edits.isEmpty)
                    Button("Write to car…") { store.confirming = true }.disabled(store.edits.isEmpty || store.port.isEmpty)
                }.disabled(store.busy)
            }
        }.padding(18).frame(minWidth: 860, minHeight: 600)
            .sheet(isPresented: $store.confirming) { ConfirmView(store: store) }
            .onAppear { store.refreshPorts() }
            .onReceive(timer) { _ in if !store.busy { store.refreshPorts() } }
    }

    @ViewBuilder private func value(_ group: Group, _ row: Row) -> some View {
        if store.editable, let f = store.backup?.fields.first(where: { $0.group == group.title && $0.name == row.name }), !f.locked, let old = store.backup?.value(f) {
            FieldEditor(field: f, old: old, value: Binding(get: { store.edits[f.id] ?? old }, set: { store.set(f, $0) }))
                .disabled(store.busy)
        } else { Text(row.value).bold() }
    }

    private func settings(_ b: Backup) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(b.carName).font(.title2.bold())
                Text("\(store.source) · \(b.date.formatted(date: .abbreviated, time: .shortened))" + (b.evo2Version.map { " · firmware \($0)" } ?? ""))
                    .foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 14) {
                    ForEach(describe(b)) { group in
                        GroupBox(group.title) {
                            VStack(spacing: 8) {
                                ForEach(group.rows) { row in
                                    HStack { Text(row.name).help(b.fields.first { $0.group == group.title && $0.name == row.name }?.note ?? row.name).foregroundStyle(.secondary); Spacer(minLength: 8); value(group, row) }
                                }
                            }.padding(6)
                        }
                    }
                }
                DisclosureGroup("Raw bytes") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(b.blocks.keys.sorted(), id: \.self) { Text("\($0): \(b.blocks[$0]!)") }
                    }.font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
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
                }.labelsHidden().fixedSize().frame(width: 115, alignment: .trailing)
            case .range(let r):
                number(Binding(get: { Int(value) }, set: { value = UInt8($0) }), Int(r.lowerBound)...Int(r.upperBound), text: "\(value)")
            case .raw: Text("\(value)").bold()
            }
        }
    }

    @ViewBuilder private func number(_ v: Binding<Int>, _ r: ClosedRange<Int>, text: String) -> some View {
        if r.count > 20 {
            Slider(value: Binding(get: { Double(v.wrappedValue) }, set: { v.wrappedValue = Int($0.rounded()) }),
                   in: Double(r.lowerBound)...Double(r.upperBound)).frame(width: 60)
        }
        Text(text).bold().monospacedDigit().frame(minWidth: 26, alignment: .trailing)
        Stepper(field.name, value: v, in: r).labelsHidden()
    }
}

struct ConfirmView: View {
    @ObservedObject var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Write these changes to the car?").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                ForEach(store.changes, id: \.field.id) { c in
                    GridRow {
                        Text("\(c.field.group): \(c.field.name)")
                        Text(c.field.text(c.old)).foregroundStyle(.secondary)
                        Image(systemName: "arrow.right")
                        Text(c.field.text(c.new)).bold()
                    }
                }
            }
            Text("The current settings are backed up first, and the car is read again afterwards. Keep the car on and the cable still. Writing with an adapter not made by Kyosho could damage the car's board.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { store.confirming = false }.keyboardShortcut(.cancelAction)
                Button("Write to car") { store.confirming = false; store.write() }.buttonStyle(.borderedProminent)
            }
        }.padding(20).frame(width: 460)
    }
}
