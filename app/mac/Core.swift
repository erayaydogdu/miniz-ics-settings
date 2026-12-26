import Foundation

// Message formats and byte meanings: see ../PROTOCOL.md. Only named, unlocked fields can be written.

enum Model: String, Codable, CaseIterable, Identifiable {
    case ve, evo2
    var id: String { rawValue }
    var title: String { self == .ve ? "MR-03 VE" : "EVO2 (MR-04 or MA-030)" }

    var reads: [ReadCommand] {
        switch self {
        case .ve: return [
            ReadCommand(block: "chassis", byte: 0xE5, length: 18, required: false),
            ReadCommand(block: "steering", byte: 0xC5, length: 18, required: true),
            ReadCommand(block: "throttle", byte: 0xA5, length: 18, required: true)]
        case .evo2: return [
            ReadCommand(block: "throttle", byte: 0xC6, length: 17, required: true),
            ReadCommand(block: "info", byte: 0xC7, length: 17, required: false),
            ReadCommand(block: "steering", byte: 0xC5, length: 21, required: true)]
        }
    }
}

struct ReadCommand {
    let block: String
    let byte: UInt8
    let length: Int      // whole reply, including the echo of our own byte
    let required: Bool
}

enum ICSError: LocalizedError, Equatable {
    case port(String), unknownCar(Int), silent, notEcho, noAnswer, short(Int, Int), checksum, marker, badFile(String)
    case notWritable, wrongCar(String), carChanged, badValue(String)
    var errorDescription: String? {
        switch self {
        case .port(let why): return "Could not open the adapter: \(why)"
        case .unknownCar(let n): return "The reply (\(n) bytes) was cut short, or this is not a car this app knows. Try again."
        case .silent: return "Nothing came back, not even our own signal. Check the wires on the adapter."
        case .notEcho: return "Unexpected signal on the wire. Check the wiring, then try again."
        case .noAnswer: return "The adapter works, but the car did not answer. Switch the car off, then hold its pairing button while switching it on. If that does not help, check that the plug is fully in."
        case .short(let got, let want): return "The reply was cut short (\(got) of \(want) bytes). Try again."
        case .checksum: return "The reply was damaged (check value is wrong). Try again."
        case .marker: return "The reply is not in the expected format. Try again."
        case .notWritable: return "This app cannot write to this car, because its model or firmware is not one the app knows. Nothing was written."
        case .wrongCar(let name): return "This backup is from another car model (\(name))."
        case .carChanged: return "The car's settings are not the ones shown here. Nothing was written. Press Read car and try again."
        case .badValue(let name): return "The value for \(name) is not allowed. Nothing was written."
        case .badFile(let why): return "This backup cannot be used: \(why)"
        }
    }
}

/// Checks the bytes after the echo: data followed by one check byte.
func validate(_ payload: [UInt8], _ cmd: ReadCommand, _ model: Model) throws {
    guard payload.count == cmd.length - 1 else { throw ICSError.short(payload.count, cmd.length - 1) }
    let sum = payload.dropLast().reduce(UInt8(0), &+)
    guard payload.last == (model == .ve ? sum : ~sum) else { throw ICSError.checksum }
    if model == .ve, cmd.byte != 0xE5, payload[0] != 0x5A { throw ICSError.marker }
}

/// Raw reply from the wire -> payload without the echo.
func payload(from reply: [UInt8], _ cmd: ReadCommand, _ model: Model) throws -> [UInt8] {
    guard let first = reply.first else { throw ICSError.silent }
    guard first == cmd.byte else { throw ICSError.notEcho }
    guard reply.count > 1 else { throw ICSError.noAnswer }
    guard reply.count >= cmd.length else { throw ICSError.short(reply.count, cmd.length) }
    let body = Array(reply[1..<cmd.length])
    try validate(body, cmd, model)
    return body
}

struct Backup: Codable, Equatable {
    var model: Model
    var date: Date
    var blocks: [String: String]   // block name -> hex bytes, check byte included

    /// Some cars never answer the model question. Kyosho's program then takes them as an MR-04 EVO2, version 1.
    /// Their throttle byte 7 holds a maximum speed. Any other value there means a reply got lost.
    var silentMR04: Bool { model == .evo2 && blocks["info"] == nil && [11, 14, 19].contains(bytes("throttle")?[7]) }

    /// The exact car, as it reports itself. EVO2 cars answer C7 with a firmware byte and a chassis byte.
    var carName: String {
        guard model == .evo2 else { return model.title }
        switch bytes("info")?[10] {
        case 0: return "MR-04 EVO2"
        case 1: return "MA-030 EVO2"
        case let n?: return "EVO2 (unknown chassis type \(n))"
        case nil: return silentMR04 ? "MR-04 EVO2" : "EVO2 (model reply missing)"
        }
    }
    /// Firmware version as Kyosho's program counts it; nil when the car does not report one.
    var evo2Version: Int? {
        guard model == .evo2, let raw = bytes("info")?[9] else { return nil }
        return raw == 0 ? 10 : max(1, Int(raw) - 6)
    }

    func bytes(_ block: String) -> [UInt8]? {
        guard let text = blocks[block] else { return nil }
        let parts = text.split(separator: " ")
        let bytes = parts.compactMap { UInt8($0, radix: 16) }
        return bytes.count == parts.count ? bytes : nil
    }
    func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }
    static func decode(_ data: Data) throws -> Backup {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let b = try? d.decode(Backup.self, from: data) else { throw ICSError.badFile("it is not a Mini-Z backup file.") }
        for cmd in b.model.reads where cmd.required || b.blocks[cmd.block] != nil {
            guard let bytes = b.bytes(cmd.block) else { throw ICSError.badFile("the \(cmd.block) data is missing or unreadable.") }
            do { try validate(bytes, cmd, b.model) } catch { throw ICSError.badFile("the \(cmd.block) data is damaged.") }
        }
        return b
    }
}

func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined(separator: " ") }

struct Row: Identifiable, Equatable {
    let name: String, value: String
    var id: String { name }
}
struct Group: Identifiable, Equatable {
    let title: String, rows: [Row]
    var id: String { title }
}


/// One setting: where it is stored and which values Kyosho's program allows.
struct Field: Identifiable {
    enum Kind { case choice([(value: UInt8, name: String)]), range(ClosedRange<UInt8>), raw }
    let group: String, name: String, block: String, index: Int, kind: Kind
    var mask: UInt8 = 0xFF        // for settings that share a byte
    var locked = false            // shown, never written
    var note: String? = nil
    var id: String { "\(group)/\(name)" }

    func allows(_ v: UInt8) -> Bool {
        switch kind {
        case .choice(let c): return c.contains { $0.value == v }
        case .range(let r): return r.contains(v)
        case .raw: return false
        }
    }
    func text(_ v: UInt8) -> String {
        switch kind {
        case .choice(let c): return c.first { $0.value == v }?.name ?? "Unknown (\(v))"
        case .range, .raw: return "\(v)"
        }
    }
}

private func levels(_ v: [UInt8]) -> Field.Kind { .choice(v.enumerated().map { ($1, "\($0 + 1)") }) }

let veFields: [Field] = [
    Field(group: "Steering", name: "Gain", block: "steering", index: 1, kind: .choice([(50, "Min"), (100, "Mid"), (255, "Strong")])),
    Field(group: "Steering", name: "Speed", block: "steering", index: 2, kind: .choice([(10, "1 (slow)"), (20, "2"), (30, "3"), (40, "4"), (255, "5 (fast)")])),
    Field(group: "Steering", name: "Punch", block: "steering", index: 3, kind: .range(1...10)),
    Field(group: "Steering", name: "Dead band", block: "steering", index: 4, kind: .choice([(1, "Narrow"), (2, "Mid"), (3, "Wide")])),
    Field(group: "Steering", name: "Damping", block: "steering", index: 5, kind: .choice([(1, "Over"), (2, "Smooth")])),
    Field(group: "Throttle", name: "Reverse timing", block: "throttle", index: 5, kind: levels([1, 5, 10, 20, 40])),
    Field(group: "Throttle", name: "Neutral brake", block: "throttle", index: 6, kind: levels([30, 40, 50, 60, 70])),
    Field(group: "Throttle", name: "Motor time constant", block: "throttle", index: 9, kind: levels([10, 15, 20, 25, 30])),
    Field(group: "Throttle", name: "Curve", block: "throttle", index: 11, kind: .choice([(255, "Negative"), (0, "Flat"), (10, "Positive")])),
    Field(group: "Throttle", name: "Starting punch", block: "throttle", index: 12, kind: levels([10, 12, 14, 16, 18])),
    Field(group: "Throttle", name: "Maximum speed", block: "throttle", index: 13, kind: .choice([(19, "Low"), (14, "Normal"), (11, "Over")])),
    Field(group: "Throttle", name: "Neutral range", block: "throttle", index: 15, kind: .choice([(8, "Narrow"), (10, "Mid"), (12, "Wide")])),
    Field(group: "Throttle", name: "Battery save", block: "throttle", index: 7, kind: .choice([(160, "On"), (130, "Off")])),
    Field(group: "Gyro", name: "Steering gain", block: "steering", index: 14, kind: .range(1...255)),
    Field(group: "Gyro", name: "Throttle gain", block: "steering", index: 15, kind: .range(1...255)),
]

/// Gyro percent, stored as 128 (off) down to 0 (full).
private let gyroPercent: Field.Kind = .choice((0...100).map { (UInt8(128 - Int((Double($0) * 1.28).rounded())), "\($0)%") })

/// EVO2 settings. From version 10, throttle byte 7 holds motor type and timing; before that, maximum speed.
func evo2Fields(version: Int) -> [Field] {
    func f(_ g: String, _ n: String, _ b: String, _ i: Int, _ k: Field.Kind, mask: UInt8 = 0xFF, locked: Bool = false, note: String? = nil) -> Field {
        Field(group: g, name: n, block: b, index: i, kind: k, mask: mask, locked: locked, note: note)
    }
    let motor = version >= 10
        ? [f("Throttle", "Motor type", "throttle", 7, .choice([(0, "Free"), (1, "Red"), (2, "Blue"), (3, "Green")]), mask: 0x0F, note: "Rev limit for the fitted motor. Free means no limit."),
           f("Throttle", "Motor timing", "throttle", 7, .choice((0...7).map { (UInt8($0 << 4), "\($0)") }), mask: 0xF0)]
        : [f("Throttle", "Maximum speed", "throttle", 7, .choice([(19, "Low"), (14, "Normal"), (11, "Over")]))]
    return [
        f("Steering", "Power L", "steering", 0, levels([10, 20, 30, 40, 50]), note: "Steering force for small movements"),
        f("Steering", "Power H", "steering", 1, levels([10, 50, 100, 200, 255]), note: "Steering force for large movements"),
        f("Steering", "Speed", "steering", 2, .choice([(10, "1 (slow)"), (20, "2"), (30, "3"), (40, "4"), (255, "5 (fast)")])),
        f("Steering", "Punch", "steering", 3, .range(1...20)),
        f("Steering", "Dead band", "steering", 4, .range(0...10)),
        f("Steering", "Damping", "steering", 5, .choice([(40, "Smooth"), (50, "Mid"), (150, "Mid-over"), (255, "Over")])),
        f("Throttle", "Motor", "throttle", 0, .choice([(4, "Brushless"), (0, "Brushed")]), mask: 4, locked: true, note: "Locked: the wrong choice could damage the motor or board."),
        f("Throttle", "Reverse", "throttle", 0, .choice([(0, "On"), (2, "Off")]), mask: 2),
        f("Throttle", "Reverse timing", "throttle", 1, .range(1...255), note: "Counted in radio signals. With a Flysky radio each step is 3 ms, so 33 is about 100 ms."),
        f("Throttle", "Neutral brake", "throttle", 2, levels([0, 10, 20, 40, 60])),
        f("Throttle", "Brake feeling", "throttle", 14, .range(1...87)),
        f("Throttle", "Motor time constant", "throttle", 4, levels([10, 15, 20, 25, 30])),
        f("Throttle", "Curve", "throttle", 5, .choice([(245, "Negative"), (0, "Flat"), (10, "Positive")])),
        f("Throttle", "Starting punch", "throttle", 6, .range(0...100)),
    ] + motor + [
        f("Throttle", "Neutral range", "throttle", 9, .choice([(2, "Narrow"), (4, "Mid"), (8, "Wide")])),
        f("Throttle", "Battery limit", "throttle", 3, .raw, locked: true, note: "Kyosho's program has no control for this."),
        f("Throttle", "Brake constant", "throttle", 8, .raw, locked: true, note: "Kyosho's program has no control for this."),
        f("Gyro", "Steering effect", "steering", 10, gyroPercent),
        f("Gyro", "Throttle effect", "throttle", 10, gyroPercent),
    ]
}

typealias Edits = [String: UInt8]   // field id -> new value

extension Backup {
    var fields: [Field] { model == .ve ? veFields : evo2Fields(version: evo2Version ?? 1) }

    /// EVO2 cars are written only when they report a chassis and firmware that Kyosho's program knows.
    var writable: Bool {
        guard model == .evo2 else { return true }
        guard let chassis = bytes("info")?[10], let v = evo2Version else {
            return silentMR04
        }
        return chassis <= 1 && (10...11).contains(v)
    }

    func value(_ f: Field) -> UInt8? { bytes(f.block).flatMap { f.index < $0.count ? $0[f.index] & f.mask : nil } }

    /// Named settings in `other` that differ from this car. Calibration, locked and unknown bytes are never copied.
    func edits(toMatch other: Backup) throws -> Edits {
        guard writable else { throw ICSError.notWritable }
        guard other.carName == carName, other.evo2Version == evo2Version else { throw ICSError.wrongCar(other.carName) }
        var e = Edits()
        for f in fields where !f.locked {
            guard let new = other.value(f), new != value(f) else { continue }
            guard f.allows(new) else { throw ICSError.badFile("its value for \(f.name) is not one this app can write.") }
            e[f.id] = new
        }
        return e
    }

    /// The same data with the edits applied and check bytes recomputed. Blocks without edits stay as they are.
    func applying(_ edits: Edits) throws -> Backup {
        guard writable else { throw ICSError.notWritable }
        var changed: [String: [UInt8]] = [:]
        for (id, v) in edits {
            guard let f = fields.first(where: { $0.id == id }), !f.locked, f.allows(v), v & ~f.mask == 0,
                  var b = changed[f.block] ?? bytes(f.block) else { throw ICSError.badValue(id) }
            b[f.index] = b[f.index] & ~f.mask | v
            changed[f.block] = b
        }
        var out = self
        for (block, var b) in changed {
            let last = b.count - 1
            func sum() -> UInt8 { b[..<last].reduce(0, &+) }
            if model == .ve {
                b[last] = sum()
            } else {
                if block == "throttle" {
                    // As Kyosho's program does: a check byte that equals a read command (C6, C7) is
                    // avoided by setting the unused top bit of the first byte.
                    b[0] &= 0x7F
                    if [0xC6, 0xC7].contains(~sum()) { b[0] |= 0x80 }
                }
                b[last] = ~sum()
            }
            out.blocks[block] = hex(b)
        }
        return out
    }

    /// Block contents without the check byte and without the EVO2 helper bit, for comparing.
    func meaning(_ block: String) -> [UInt8]? {
        guard var b = bytes(block)?.dropLast() else { return nil }
        if model == .evo2, block == "throttle" { b[0] &= 0x7F }
        return Array(b)
    }
}

func describe(_ backup: Backup) -> [Group] {
    ["Steering", "Throttle", "Gyro"].map { title in
        Group(title: title, rows: backup.fields.filter { $0.group == title }.compactMap { f in
            backup.value(f).map { Row(name: f.name, value: f.text($0)) }
        })
    }
}
