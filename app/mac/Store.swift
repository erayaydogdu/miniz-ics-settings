import Foundation
#if canImport(Combine)
import Combine
#endif

// What the app does, without any windows. Used by the Mac and the Ubuntu app.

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

    var findPorts: () -> [Adapter] = { adapterPorts() }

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
        let found = findPorts()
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
