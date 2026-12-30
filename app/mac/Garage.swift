import Foundation

/// Cars and their saved setups, kept as plain files:
/// Garage/<car name>/car.json, Setups/<name>.json, Automatic/<date>.json
struct Car: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var kind: String          // the model as the car reports it, such as "MA-030 EVO2"
    var idBlock: String?      // identification bytes from the car; may not be unique
}

struct SavedSetup: Identifiable, Equatable {
    let url: URL, backup: Backup, automatic: Bool
    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

extension Backup {
    /// A hint for suggesting which saved car this is; the user confirms it. It never decides the model. The EVO2 model reply is the same for every car of one model and firmware,
    /// so the calibration is added. This app never changes it, but another program could.
    var idBlock: String? {
        guard model == .evo2 else { return blocks["chassis"] }
        guard let s = bytes("steering"), let t = bytes("throttle") else { return nil }
        let calibration = "calibration " + hex(Array(s[14...18]) + [t[3], t[8], t[12], t[13]])
        return [blocks["info"], calibration].compactMap { $0 }.joined(separator: " ")
    }
}

struct Garage {
    let root: URL             // holds "Garage" and, for backups without a car, "Backups"
    private(set) var cars: [Car] = []
    private(set) var setups: [UUID: [SavedSetup]] = [:]
    private(set) var unsorted: [SavedSetup] = []
    private var folders: [UUID: URL] = [:]
    private var fm: FileManager { .default }

    static let standardRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Mini-Z Settings", isDirectory: true)
    var garageFolder: URL { root.appendingPathComponent("Garage", isDirectory: true) }

    init(root: URL = Garage.standardRoot) { self.root = root; reload() }

    mutating func reload() {
        cars = []; setups = [:]; folders = [:]
        for dir in contents(garageFolder) {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("car.json")),
                  var car = try? JSONDecoder().decode(Car.self, from: data), folders[car.id] == nil else { continue }
            if ["EVO2 (the car did not report its model)", "EVO2, older firmware"].contains(car.kind) { car.kind = "MR-04 EVO2" }   // names used in 0.7 and 0.8
            cars.append(car); folders[car.id] = dir
            setups[car.id] = read(dir.appendingPathComponent("Setups"), automatic: false).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                + read(dir.appendingPathComponent("Automatic"), automatic: true).sorted { $0.backup.date > $1.backup.date }
        }
        upgradeIDs()
        cars.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        unsorted = read(root.appendingPathComponent("Backups"), automatic: true).sorted { $0.backup.date > $1.backup.date }
    }
    /// Before 0.9 an EVO2 car was saved with its model reply only. Its own saved setups hold the rest.
    private mutating func upgradeIDs() {
        for i in cars.indices {
            guard let old = cars[i].idBlock, cars[i].kind.contains("EVO2"), !old.contains("calibration"), let dir = folders[cars[i].id] else { continue }
            let ids = Set((setups[cars[i].id] ?? []).filter { $0.backup.blocks["info"] == old }.compactMap(\.backup.idBlock))
            guard ids.count == 1 else { continue }
            cars[i].idBlock = ids.first
            try? JSONEncoder().encode(cars[i]).write(to: dir.appendingPathComponent("car.json"), options: .atomic)
        }
    }
    private func contents(_ dir: URL) -> [URL] {
        (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    }
    private func read(_ dir: URL, automatic: Bool) -> [SavedSetup] {
        contents(dir).filter { $0.pathExtension == "json" }.compactMap { url in
            (try? Backup.decode(Data(contentsOf: url))).map { SavedSetup(url: url, backup: $0, automatic: automatic) }
        }
    }

    static func safe(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        return cleaned.isEmpty ? "Unnamed" : String(cleaned.prefix(80))
    }
    /// A path that does not exist yet, adding 2, 3, ... when needed. Nothing is ever overwritten.
    private func free(_ dir: URL, _ name: String, ext: String?) -> URL {
        func make(_ n: Int) -> URL {
            let u = dir.appendingPathComponent(n == 1 ? name : "\(name) \(n)")
            return ext.map { u.appendingPathExtension($0) } ?? u
        }
        return (1...).lazy.map(make).first { !fm.fileExists(atPath: $0.path) }!
    }

    /// The one car to suggest. None when no car or several cars match.
    func match(_ b: Backup) -> Car? {
        guard let id = b.idBlock else { return nil }
        let found = cars.filter { $0.kind == b.carName && $0.idBlock == id }
        return found.count == 1 ? found[0] : nil
    }
    func car(of url: URL) -> Car? { cars.first { folders[$0.id].map { url.path.hasPrefix($0.path + "/") } ?? false } }
    func matchingUnsorted(_ b: Backup) -> [SavedSetup] {
        unsorted.filter { b.idBlock != nil && $0.backup.idBlock == b.idBlock && $0.backup.carName == b.carName }
    }

    mutating func addCar(_ name: String, for b: Backup) throws -> Car {
        let car = Car(name: name, kind: b.carName, idBlock: b.idBlock)
        let dir = free(garageFolder, Self.safe(name), ext: nil)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(car).write(to: dir.appendingPathComponent("car.json"), options: .atomic)
        reload(); return car
    }
    mutating func rename(_ car: Car, to name: String) throws {
        guard let old = folders[car.id] else { return }
        var c = car; c.name = name
        try JSONEncoder().encode(c).write(to: old.appendingPathComponent("car.json"), options: .atomic)
        if old.lastPathComponent != Self.safe(name) { try fm.moveItem(at: old, to: free(garageFolder, Self.safe(name), ext: nil)) }
        reload()
    }
    /// The user said which car this is, so remember how to recognise it.
    mutating func learn(_ car: Car, from b: Backup) throws {
        guard car.kind == b.carName, let id = b.idBlock, id != car.idBlock, let dir = folders[car.id] else { return }
        var c = car; c.idBlock = id
        try JSONEncoder().encode(c).write(to: dir.appendingPathComponent("car.json"), options: .atomic)
        reload()
    }
    func folder(for car: Car?, automatic: Bool) -> URL {
        guard let car, let dir = folders[car.id] else { return root.appendingPathComponent("Backups", isDirectory: true) }
        return dir.appendingPathComponent(automatic ? "Automatic" : "Setups", isDirectory: true)
    }
    mutating func save(_ b: Backup, name: String, car: Car) throws -> URL {
        let dir = folder(for: car, automatic: false)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = free(dir, Self.safe(name), ext: "json")
        try b.encoded().write(to: url, options: .withoutOverwriting)
        reload(); return url
    }
    static func automaticBackup(_ b: Backup, in dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        try b.encoded().write(to: dir.appendingPathComponent("\(f.string(from: Date())) before write.json"), options: .withoutOverwriting)
    }
    mutating func rename(_ s: SavedSetup, to name: String) throws -> URL {
        guard s.name != Self.safe(name) else { return s.url }
        let url = free(s.url.deletingLastPathComponent(), Self.safe(name), ext: "json")
        try fm.moveItem(at: s.url, to: url); reload(); return url
    }
    mutating func move(_ list: [SavedSetup], to car: Car) throws {
        for s in list where s.backup.carName == car.kind {
            let dir = folder(for: car, automatic: s.automatic)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try fm.moveItem(at: s.url, to: free(dir, s.name, ext: "json"))
        }
        reload()
    }
    mutating func trash(_ s: SavedSetup) throws { try moveToTrash(s.url); reload() }
    mutating func trash(_ car: Car) throws { if let d = folders[car.id] { try moveToTrash(d) }; reload() }
}

/// Nothing is deleted for good: the file or folder goes to the desktop's own Trash.
func moveToTrash(_ url: URL) throws {
    #if os(Linux)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/gio")
    p.arguments = ["trash", "--", url.path]
    try p.run(); p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    #else
    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    #endif
}
