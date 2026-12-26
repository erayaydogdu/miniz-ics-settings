import Foundation

// Message formats and byte meanings: see ../PROTOCOL.md. Writing exists for the MR-03 VE only.

enum Model: String, Codable, CaseIterable, Identifiable {
    case ve, evo2
    var id: String { rawValue }
    var title: String { self == .ve ? "MR-03 VE" : "MR-04 EVO2 / MA-030 EVO2" }

    var reads: [ReadCommand] {
        switch self {
        case .ve: return [
            ReadCommand(block: "chassis", byte: 0xE5, length: 18, required: false),
            ReadCommand(block: "steering", byte: 0xC5, length: 18, required: true),
            ReadCommand(block: "throttle", byte: 0xA5, length: 18, required: true)]
        case .evo2: return [
            ReadCommand(block: "throttle", byte: 0xC6, length: 17, required: true),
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
    case port(String), silent, notEcho, noAnswer, short(Int, Int), checksum, marker, badFile(String)
    case notWritable, carChanged, badValue(String)
    var errorDescription: String? {
        switch self {
        case .port(let why): return "Could not open the adapter: \(why)"
        case .silent: return "Nothing came back, not even our own signal. Check the wires on the adapter."
        case .notEcho: return "Unexpected signal on the wire. Check the wiring, then try again."
        case .noAnswer: return "The adapter works, but the car did not answer. Check that the car is in setup mode and the plug is seated."
        case .short(let got, let want): return "The reply was cut short (\(got) of \(want) bytes). Try again."
        case .checksum: return "The reply was damaged (check value is wrong). Try again."
        case .marker: return "The reply is not in the expected format. Check that the right car is selected."
        case .notWritable: return "Writing is only available for the MR-03 VE."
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

private func pick(_ b: UInt8, _ names: [UInt8: String]) -> String { names[b] ?? "Unknown (\(b))" }
private func level(_ b: UInt8, _ values: [UInt8]) -> String {
    values.firstIndex(of: b).map { "\($0 + 1)" } ?? "Unknown (\(b))"
}
private func evo2Gyro(_ b: UInt8) -> String {   // 128 = off, 0 = full
    b <= 128 ? "\(Int((Double(128 - Int(b)) * 100 / 128).rounded()))%" : "Unknown (\(b))"
}

/// One MR-03 VE setting: where it is stored and which values Kyosho's program allows.
struct Field: Identifiable {
    enum Kind { case choice([(value: UInt8, name: String)]), range(ClosedRange<UInt8>) }
    let group: String, name: String, block: String, index: Int, kind: Kind
    var id: String { "\(group)/\(name)" }

    func allows(_ v: UInt8) -> Bool {
        switch kind {
        case .choice(let c): return c.contains { $0.value == v }
        case .range(let r): return r.contains(v)
        }
    }
    func text(_ v: UInt8) -> String {
        switch kind {
        case .choice(let c): return c.first { $0.value == v }?.name ?? "Unknown (\(v))"
        case .range: return "\(v)"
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

typealias Edits = [String: UInt8]   // field id -> new value

extension Backup {
    func value(_ f: Field) -> UInt8? { bytes(f.block).flatMap { f.index < $0.count ? $0[f.index] : nil } }

    /// Named settings in `other` that differ from this car. Calibration and unknown bytes are never copied.
    func edits(toMatch other: Backup) throws -> Edits {
        guard model == .ve, other.model == .ve else { throw ICSError.notWritable }
        var e = Edits()
        for f in veFields {
            guard let new = other.value(f), new != value(f) else { continue }
            guard f.allows(new) else { throw ICSError.badFile("its value for \(f.name) is not one this app can write.") }
            e[f.id] = new
        }
        return e
    }

    /// The same data with the edits applied and check bytes recomputed.
    func applying(_ edits: Edits) throws -> Backup {
        guard model == .ve else { throw ICSError.notWritable }
        var out = self
        for (id, v) in edits {
            guard let f = veFields.first(where: { $0.id == id }), f.allows(v), var b = out.bytes(f.block) else { throw ICSError.badValue(id) }
            b[f.index] = v
            b[16] = b[..<16].reduce(0, &+)
            out.blocks[f.block] = hex(b)
        }
        return out
    }
}

func describe(_ backup: Backup) -> [Group] {
    guard let s = backup.bytes("steering"), let t = backup.bytes("throttle") else { return [] }
    switch backup.model {
    case .ve:
        return ["Steering", "Throttle", "Gyro"].map { title in
            Group(title: title, rows: veFields.filter { $0.group == title }.map {
                Row(name: $0.name, value: $0.text($0.block == "steering" ? s[$0.index] : t[$0.index]))
            })
        }
    case .evo2:
        let punch = Int(t[6])
        return [
            Group(title: "Steering", rows: [
                Row(name: "Power L", value: level(s[0], [10, 20, 30, 40, 50])),
                Row(name: "Power H", value: level(s[1], [10, 50, 100, 200, 255])),
                Row(name: "Speed", value: pick(s[2], [10: "1 (slow)", 20: "2", 30: "3", 40: "4", 255: "5 (fast)"])),
                Row(name: "Punch", value: "\(s[3])"),
                Row(name: "Dead band", value: "\(s[4])"),
                Row(name: "Damping", value: pick(s[5], [40: "Smooth", 50: "Mid", 150: "Mid-over", 240: "Over", 255: "Over"]))]),
            Group(title: "Throttle", rows: [
                Row(name: "Motor", value: t[0] & 4 != 0 ? "Brushless" : "Brushed"),
                Row(name: "Reverse", value: t[0] & 2 != 0 ? "Off" : "On"),
                Row(name: "Reverse timing (raw)", value: "\(t[1])"),
                Row(name: "Neutral brake", value: level(t[2], [0, 10, 20, 40, 60])),
                Row(name: "Battery limit (raw)", value: "\(t[3])"),
                Row(name: "Motor time constant", value: level(t[4], [10, 15, 20, 25, 30])),
                Row(name: "Curve", value: pick(t[5], [245: "Negative", 0: "Flat", 10: "Positive"])),
                Row(name: "Starting punch", value: punch >= 10 && punch % 10 == 0 ? "\((punch - 10) / 10)" : "Raw \(punch)"),
                Row(name: "Maximum speed", value: pick(t[7], [34: "Low A", 29: "Low B", 24: "Low C", 19: "Low", 14: "Normal", 11: "Over"])),
                Row(name: "Brake constant (raw)", value: "\(t[8])"),
                Row(name: "Neutral range", value: pick(t[9], [2: "Narrow", 4: "Mid", 8: "Wide"]))]),
            Group(title: "Gyro", rows: [
                Row(name: "Steering effect", value: evo2Gyro(s[10])),
                Row(name: "Throttle effect", value: evo2Gyro(t[10]))])]
    }
}
