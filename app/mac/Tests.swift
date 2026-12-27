import AppKit
import SwiftUI

func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }
nonisolated(unsafe) var failures = 0

/// Pretend car on a pseudo-terminal: echoes each byte, then answers.
func pretendCar(_ replies: [UInt8: [UInt8]]) -> String {
    let m = posix_openpt(O_RDWR | O_NOCTTY); grantpt(m); unlockpt(m)
    let path = String(cString: ptsname(m))
    let keep = open(path, O_RDWR | O_NOCTTY)
    var t = termios(); tcgetattr(keep, &t); cfmakeraw(&t); tcsetattr(keep, TCSANOW, &t)
    Thread.detachNewThread {
        var b: UInt8 = 0
        while read(m, &b, 1) == 1 {
            let out = [b] + (replies[b] ?? [])
            for part in [out.prefix(5), out.dropFirst(5)] where !part.isEmpty {
                _ = Array(part).withUnsafeBytes { write(m, $0.baseAddress, $0.count) }
                usleep(20000)
            }
        }
    }
    return path
}
/// Pretend VE that stores writes. Faults: "noack" stores but stays silent, "ignore" confirms but stores nothing, "dead" stops answering after a write.
final class WritableCar: @unchecked Sendable {
    var mem: [UInt8: [UInt8]]; var writes: [[UInt8]] = []; var path = ""
    init(_ start: [UInt8: [UInt8]], evo2: Bool = false, fault: String = "") {
        mem = start
        let m = posix_openpt(O_RDWR | O_NOCTTY); grantpt(m); unlockpt(m)
        path = String(cString: ptsname(m))
        let keep = open(path, O_RDWR | O_NOCTTY)
        var t = termios(); tcgetattr(keep, &t); cfmakeraw(&t); tcsetattr(keep, TCSANOW, &t)
        Thread.detachNewThread { [self] in
            func next() -> UInt8? { var b: UInt8 = 0; return read(m, &b, 1) == 1 ? b : nil }
            while let c = next() {
                var out = [c]
                if let target: UInt8 = (evo2 ? [0xD5: 0xC5, 0xD6: 0xC6] : [0xD5: 0xC5, 0xB5: 0xA5])[c] {
                    let body = (0..<(evo2 ? mem[target]!.count : 17)).compactMap { _ in next() }
                    out += body; writes.append(out)
                    let sum = body.dropLast().reduce(0, &+)
                    if body.last == (evo2 ? ~sum : sum) {
                        if fault != "ignore" { mem[target] = body }
                        if fault == "" || fault == "ignore" { out.append(6) }
                    }
                } else if !(fault == "dead" && !writes.isEmpty) { out += mem[c] ?? [] }
                _ = out.withUnsafeBytes { write(m, $0.baseAddress, $0.count) }
            }
        }
    }
}
func bytes(_ s: String) -> [UInt8] { s.split(separator: " ").map { UInt8($0, radix: 16)! } }
func evo(_ d: [UInt8]) -> [UInt8] { d + [~d.reduce(0, &+)] }

@main struct Tests {
    @MainActor static func main() throws {
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        let real = try Backup.decode(Data(contentsOf: file))
        let v = Dictionary(uniqueKeysWithValues: describe(real).flatMap { g in g.rows.map { ("\(g.title)/\($0.name)", $0.value) } })
        let screens = ["Steering/Gain": "Strong", "Steering/Speed": "5 (fast)", "Steering/Punch": "8", "Steering/Dead band": "Wide",
            "Steering/Damping": "Smooth", "Throttle/Reverse timing": "1", "Throttle/Neutral brake": "1", "Throttle/Motor time constant": "5",
            "Throttle/Curve": "Flat", "Throttle/Starting punch": "5", "Throttle/Maximum speed": "Over", "Throttle/Neutral range": "Wide",
            "Throttle/Battery save": "Off", "Gyro/Steering gain": "180", "Gyro/Throttle gain": "60"]
        check(v == screens, "real MR-03 VE data gives the same 15 settings as the phone screenshots")

        let ve: [UInt8: [UInt8]] = [0xE5: real.bytes("chassis")!, 0xC5: real.bytes("steering")!, 0xA5: real.bytes("throttle")!]
        check(try readCar(.ve, port: pretendCar(ve), pause: 0.01).blocks == real.blocks, "VE read over a pretend serial line")
        var noChassis = ve; noChassis[0xE5] = nil
        check(try readCar(.ve, port: pretendCar(noChassis), pause: 0.01).blocks.count == 2, "VE read works without the chassis reply")

        let st = evo([30, 100, 255, 6, 3, 50, 0, 0, 0, 0, 64, 0, 0, 0, 0, 0, 0, 0, 0])
        let th = evo([4, 20, 20, 0, 20, 245, 40, 14, 0, 4, 128, 0, 0, 0, 0])
        let e = try readCar(.evo2, port: pretendCar([0xC5: st, 0xC6: th]), pause: 0.01)
        let ev = Dictionary(uniqueKeysWithValues: describe(e).flatMap { g in g.rows.map { ("\(g.title)/\($0.name)", $0.value) } })
        check(ev["Steering/Power L"] == "3" && ev["Steering/Power H"] == "3" && ev["Steering/Damping"] == "Mid" && ev["Throttle/Motor"] == "Brushless"
              && ev["Throttle/Reverse"] == "On" && ev["Throttle/Curve"] == "Negative" && ev["Throttle/Maximum speed"] == "Normal"
              && ev["Gyro/Steering effect"] == "50%" && ev["Gyro/Throttle effect"] == "0%", "EVO2 made-up data is named correctly")
        check(e.carName == "MR-04 EVO2", "a car that never reports its model is an MR-04 EVO2, as in Kyosho's program")
        let ma = try Backup.decode(Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent("ma030evo2_20261226.json")))
        let maWire: [UInt8: [UInt8]] = [0xC5: ma.bytes("steering")!, 0xC6: ma.bytes("throttle")!, 0xC7: ma.bytes("info")!]
        let maRead = try readCar(.evo2, port: pretendCar(maWire), pause: 0.01)
        let mv = Dictionary(uniqueKeysWithValues: describe(maRead).flatMap(\.rows).map { ($0.name, $0.value) })
        check(maRead.blocks == ma.blocks && ma.carName == "MA-030 EVO2" && ma.evo2Version == 11, "the real MA-030 EVO2 reply is recognised")
        check(mv["Motor type"] == "Free" && mv["Motor timing"] == "0" && mv["Starting punch"] == "14" && mv["Maximum speed"] == nil
              && !mv.values.contains { $0.hasPrefix("Unknown") }, "its motor type, timing and punch are named, nothing is unknown")
        var mr = maWire; mr[0xC7]![10] = 0; mr[0xC7]![15] &+= 1
        check(try readCar(.evo2, port: pretendCar(mr), pause: 0.01).carName == "MR-04 EVO2", "chassis type 0 is shown as MR-04 EVO2")
        check(try Backup.decode(e.encoded()) == e, "backup save and open round trip")

        func fails(_ want: ICSError, _ r: [UInt8: [UInt8]], _ what: String) {
            do { _ = try readCar(.ve, port: pretendCar(r), pause: 0.01); check(false, what) }
            catch { check(error as? ICSError == want, what) }
        }
        fails(.noAnswer, [:], "car silent is reported")
        var bad = ve; bad[0xC5]![3] ^= 1
        fails(.checksum, bad, "damaged reply is rejected")
        var b2 = real; b2.blocks["steering"] = "5a 00"
        check((try? Backup.decode(b2.encoded())) == nil, "damaged backup is rejected")
        check(Set(Model.allCases.flatMap(\.reads).map(\.byte)) == [0xE5, 0xC5, 0xA5, 0xC6, 0xC7], "reading uses only read commands")

        // Writing
        var saved: [Backup] = []
        func run(_ car: WritableCar, _ e: Edits, shown: Backup? = nil) throws -> WriteOutcome {
            saved = []
            return try writeCar(shown: shown ?? real, edits: e, port: car.path, pause: 0.01, ackTimeout: 0.3) { saved.append($0) }
        }
        let c1 = WritableCar(ve)
        if case .verified(let after) = try run(c1, ["Steering/Gain": 100]) {
            check(c1.writes == [bytes("d5 5a 64 ff 08 03 02 ff bc 44 88 78 ff 2c 05 b4 3c e9")], "one steering edit sends exactly one steering write, one byte and check changed")
            check(saved.first?.blocks == real.blocks, "backup is saved before writing")
            let back = try after.edits(toMatch: real)
            if case .verified(let restored) = try run(c1, back, shown: after) { check(restored.blocks == real.blocks, "restore brings back every original byte") } else { check(false, "restore") }
        } else { check(false, "write is verified") }
        let c2 = WritableCar(ve)
        _ = try run(c2, ["Throttle/Curve": 10, "Gyro/Steering gain": 90])
        check(c2.writes.map(\.first) == [0xD5, 0xB5], "edits in both parts send steering, then throttle")
        for f in veFields {   // every field changes only its own byte
            let v = (UInt8.min...UInt8.max).first { f.allows($0) && $0 != real.value(f) }!
            let t = try real.applying([f.id: v])
            let diff = ["steering", "throttle"].flatMap { b in zip(real.bytes(b)!, t.bytes(b)!).enumerated().filter { $1.0 != $1.1 }.map { "\(b)\($0.offset)" } }
            if Set(diff) != ["\(f.block)\(f.index)", "\(f.block)16"] { check(false, "\(f.id) touches only its own byte") }
        }
        check(true, "every setting was tried for touching only its own byte")
        func refused(_ car: WritableCar, _ want: ICSError?, _ what: String, _ go: () throws -> WriteOutcome) {
            do { _ = try go(); check(false, what) } catch { check((want == nil || error as? ICSError == want) && car.writes.isEmpty, what) }
        }
        var other = ve; other[0xC5] = try real.applying(["Steering/Punch": 3]).bytes("steering")!
        let c3 = WritableCar(other); refused(c3, .carChanged, "a different car is refused, nothing written") { try run(c3, ["Steering/Gain": 100]) }
        let c4 = WritableCar(ve); refused(c4, .badValue("Steering/Gain"), "a value outside Kyosho's list is refused, nothing written") { try run(c4, ["Steering/Gain": 77]) }
        var lost = ma; lost.blocks["info"] = nil
        check(lost.carName == "EVO2 (model reply missing)", "an MA-030 whose model reply got lost is not called an MR-04")
        let c5 = WritableCar(maWire, evo2: true); refused(c5, .notWritable, "a newer EVO2 whose model reply got lost is refused, nothing written") { try run(c5, ["Steering/Punch": 9], shown: lost) }
        let c6 = WritableCar(ve); refused(c6, nil, "no backup, no write") {
            try writeCar(shown: real, edits: ["Steering/Gain": 100], port: c6.path, pause: 0.01) { _ in throw ICSError.badFile("disk full") } }
        let both: Edits = ["Steering/Gain": 100, "Throttle/Curve": 10]
        let c7 = WritableCar(ve, fault: "noack")
        if case .different = try run(c7, both) { check(c7.writes.count == 1, "no confirmation: stops, reports the difference, never resends") } else { check(false, "no confirmation") }
        let c8 = WritableCar(ve, fault: "ignore")
        if case .different = try run(c8, ["Steering/Gain": 100]) { check(true, "a write the car ignored is not called a success") } else { check(false, "ignored write") }
        let c9 = WritableCar(ve, fault: "dead")
        if case .unknown = try run(c9, ["Steering/Gain": 100]) { check(true, "a car that goes silent is reported as unknown") } else { check(false, "silent after write") }

        // EVO2 writing
        check(ma.fields.filter { !$0.locked && !$0.allows(ma.value($0)!) }.isEmpty, "every value on the real MA-030 is one the app can also write back")
        let m1 = WritableCar(maWire, evo2: true)
        if case .verified(let after) = try run(m1, ["Throttle/Starting punch": 15], shown: ma) {
            check(m1.writes == [bytes("d6 04 21 14 5b 14 00 0f 00 0a 04 5a ff 80 c8 57 42")], "EVO2: one throttle edit sends exactly one throttle write, one byte and check changed")
            if case .verified(let r) = try run(m1, after.edits(toMatch: ma), shown: after) { check(r.blocks == ma.blocks, "EVO2: restore brings back every original byte") } else { check(false, "EVO2 restore") }
        } else { check(false, "EVO2 write is verified") }
        let m2 = WritableCar(maWire, evo2: true)
        _ = try run(m2, ["Steering/Punch": 9, "Throttle/Motor timing": 0x20, "Throttle/Motor type": 1], shown: ma)
        check(m2.writes.map(\.first) == [0xD5, 0xD6] && m2.mem[0xC6]![7] == 0x21, "EVO2: motor type and timing share a byte without disturbing each other")
        var avoided = 0
        for f in ma.fields where !f.locked {
            for v in UInt8.min...UInt8.max where f.allows(v) {
                let t = try ma.applying([f.id: v]), a = ma.meaning(f.block)!, b = t.meaning(f.block)!
                let other = f.block == "steering" ? "throttle" : "steering"
                let onlyOwn = a.indices.allSatisfy { a[$0] & ($0 == f.index ? ~f.mask : 0xFF) == b[$0] & ($0 == f.index ? ~f.mask : 0xFF) }
                let last = t.bytes("throttle")!.last!
                if t.bytes("throttle")![0] & 0x80 != 0 { avoided += 1 }
                if !onlyOwn || t.value(f) != v || t.blocks[other] != ma.blocks[other] || last == 0xC6 || last == 0xC7 { check(false, "\(f.id) = \(v)") }
            }
        }
        check(avoided > 0, "EVO2: every allowed value changes only its own bits, and the check byte is never C6 or C7 (\(avoided) avoided)")
        let tricky = ma.fields.lazy.filter { $0.block == "throttle" && !$0.locked }.flatMap { f in (UInt8.min...UInt8.max).filter(f.allows).map { [f.id: $0] } }
            .first { (try? ma.applying($0).bytes("throttle")![0] & 0x80) == 0x80 }!
        let m3 = WritableCar(maWire, evo2: true)
        if case .verified = try run(m3, tricky, shown: ma) { check(true, "EVO2: a write using the helper bit is still verified") } else { check(false, "EVO2 helper bit") }
        let m4 = WritableCar(maWire, evo2: true); refused(m4, .badValue("Throttle/Motor"), "EVO2: the locked motor choice cannot be written") { try run(m4, ["Throttle/Motor": 0], shown: ma) }
        let m5 = WritableCar(mr, evo2: true); refused(m5, .carChanged, "EVO2: an MR-04 swapped in for the MA-030 is refused") { try run(m5, ["Steering/Punch": 9], shown: ma) }
        var newer = ma; var ni = ma.bytes("info")!; ni[9] = 0x12; ni[15] &-= 1; newer.blocks["info"] = hex(ni)
        check(!newer.writable, "EVO2: firmware newer than Kyosho's program knows is read-only")
        check((try? ma.edits(toMatch: real)) == nil, "a VE backup cannot be restored to an EVO2")
        let m6 = WritableCar(maWire, evo2: true, fault: "noack")
        if case .different = try run(m6, ["Steering/Punch": 9, "Throttle/Starting punch": 15], shown: ma) { check(m6.writes.count == 1, "EVO2: no confirmation stops before the throttle write") } else { check(false, "EVO2 no confirmation") }

        // Car type detection
        check(try readAnyCar(port: pretendCar(ve), pause: 0.01).blocks == real.blocks, "an MR-03 VE is recognised without choosing it")
        check(try readAnyCar(port: pretendCar(maWire), pause: 0.01).blocks == ma.blocks, "an MA-030 EVO2 is recognised without choosing it")
        check(try readAnyCar(port: pretendCar(mr), pause: 0.01).carName == "MR-04 EVO2", "an MR-04 EVO2 is recognised without choosing it")
        let w1 = WritableCar(ve), w2 = WritableCar(maWire, evo2: true)
        _ = try readAnyCar(port: w1.path, pause: 0.01); _ = try readAnyCar(port: w2.path, pause: 0.01)
        check(w1.writes.isEmpty && w2.writes.isEmpty, "detection never writes")
        var cut = maWire; cut[0xC5] = Array(maWire[0xC5]!.prefix(17)); var hurt = maWire; hurt[0xC5]![3] ^= 1
        for (r, want, what) in [([:], ICSError.noAnswer, "silent car"), (cut, .checksum, "EVO2 reply cut to VE length"), (hurt, .checksum, "damaged reply"), ([0xC5: [1, 2, 3]], .unknownCar(3), "unknown reply")] as [([UInt8: [UInt8]], ICSError, String)] {
            do { _ = try readAnyCar(port: pretendCar(r), pause: 0.01); check(false, "detection: \(what)") }
            catch { check(error as? ICSError == want, "detection: \(what) is reported, not guessed") }
        }

        // Explanations and graphs
        let v10: Backup = { var x = ma; var i = x.bytes("info")!; i[9] = 0; i[15] &+= 0x11; x.blocks["info"] = hex(i); return x }()
        for (b, n) in [(real, "VE"), (ma, "EVO2"), (v10, "EVO2 firmware 10"), (e, "old EVO")] {
            let missing = b.fields.filter { b.help($0) == nil }.map(\.id)
            check(missing.isEmpty, "\(n): every setting has an explanation \(missing)")
        }
        let wrongDefaults = [real, ma].flatMap { b in b.fields.filter { f in
            guard case .choice(let c) = f.kind, let d = b.help(f)?.standard else { return false }
            return !c.contains { $0.name == d } }.map(\.id) }
        check(wrongDefaults.isEmpty, "defaults use the same words as the menus \(wrongDefaults)")
        let shape = GraphShape(ma)
        let moves = ["Throttle/Starting punch": UInt8(40), "Throttle/Motor time constant": 30, "Throttle/Curve": 10, "Throttle/Neutral brake": 60, "Throttle/Motor timing": 0x30,
                     "Throttle/Motor type": 1, "Steering/Speed": 10, "Steering/Punch": 2, "Steering/Damping": 255, "Steering/Dead band": 9, "Steering/Power L": 50, "Steering/Power H": 10]
        let still = try moves.filter { try GraphShape(ma.applying([$0.key: $0.value])) == shape }.map(\.key)
        check(still.isEmpty, "changing a drawn setting redraws its graph \(still)")
        let inRange = [real, ma].map(GraphShape.init).allSatisfy { g in (0...100).allSatisfy { i in let x = Double(i) / 100; return [g.rpm(x), g.angle(x), g.force(x)].allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 } } }
        check(inRange, "graph lines stay inside the graph")

        // Factory settings, compared with the byte tables in Kyosho's programs
        let veTable: [String: [UInt8]] = ["steering": [90, 100, 255, 2, 2, 1, 255, 188, 68, 136, 120, 255, 44, 5, 90, 60],
                                          "throttle": [90, 127, 197, 57, 0, 20, 50, 130, 25, 20, 100, 255, 14, 14, 10, 10]]
        let vf = try real.applying(real.factoryEdits())
        check(vf.fields.allSatisfy { vf.value($0) == veTable[$0.block]![$0.index] }, "VE factory settings match Kyosho's reset table")
        let named = Set(veFields.map { "\($0.block)\($0.index)" })
        check(["steering", "throttle"].allSatisfy { b in (0..<16).allSatisfy { named.contains("\(b)\($0)") || vf.bytes(b)![$0] == real.bytes(b)![$0] } }, "VE factory settings leave calibration alone")
        let messy = try ma.applying(["Steering/Power L": 50, "Steering/Damping": 40, "Throttle/Curve": 245, "Throttle/Motor timing": 0x50, "Throttle/Motor type": 2, "Throttle/Reverse": 2,
                                     "Throttle/Brake feeling": 20, "Throttle/Reverse timing": 17, "Gyro/Steering effect": 128, "Gyro/Throttle effect": 0])
        let mf = try messy.applying(messy.factoryEdits())
        check(mf.blocks == (try ma.applying(["Throttle/Starting punch": 10, "Throttle/Reverse timing": 17])).blocks, "EVO2 factory settings: Kyosho's values, reverse timing and calibration untouched")
        check((try v10.factoryEdits()) == ["Throttle/Starting punch": 2], "EVO2 firmware 10 gets its own starting punch")
        check((try? lost.factoryEdits()) == nil, "no factory settings when the model reply got lost")

        // Real MR-04 EVO2, which never answers the model question
        let mr04 = try Backup.decode(Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent("mr04evo2_20261226.json")))
        let mrWire: [UInt8: [UInt8]] = [0xC5: mr04.bytes("steering")!, 0xC6: mr04.bytes("throttle")!]
        check(try readAnyCar(port: pretendCar(mrWire), pause: 0.01).blocks == mr04.blocks && mr04.writable, "the real MR-04 EVO2 is read and can be edited")
        check(mr04.fields.allSatisfy { $0.locked || $0.allows(mr04.value($0)!) }, "every value on the real MR-04 is one the app can also write back")
        check(describe(mr04).flatMap(\.rows).contains(Row(name: "Maximum speed", value: "Normal")), "the MR-04 has maximum speed instead of motor type")
        let o1 = WritableCar(mrWire, evo2: true)
        if case .verified(let after) = try run(o1, ["Steering/Punch": 9, "Throttle/Maximum speed": 19], shown: mr04) {
            check(o1.writes.map(\.first) == [0xD5, 0xD6] && o1.mem[0xC6]![7] == 19, "MR-04: steering and throttle edits are written and verified")
            if case .verified(let r) = try run(o1, after.edits(toMatch: mr04), shown: after) { check(r.blocks == mr04.blocks, "MR-04: restore brings back every original byte") } else { check(false, "MR-04 restore") }
        } else { check(false, "MR-04 write is verified") }
        check((try? mr04.edits(toMatch: ma)) == nil && (try? ma.edits(toMatch: mr04)) == nil, "setups cannot be mixed between the MR-04 and the MA-030")
        check(try mr04.applying(["Throttle/Starting punch": 30, "Steering/Punch": 4, "Throttle/Brake feeling": 40]).idBlock == mr04.idBlock, "tuning does not change how such a car is recognised")
        let mw = WritableCar(maWire, evo2: true)
        if case .verified = try run(mw, ma.factoryEdits(), shown: ma) { check(mw.mem[0xC6]![6] == 10, "EVO2 factory settings are written and verified") } else { check(false, "EVO2 factory write") }

        // Garage, in a temporary folder
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("garage-\(UUID())")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try Garage.automaticBackup(ma, in: tmp.appendingPathComponent("Backups"))
        var g = Garage(root: tmp)
        check(g.unsorted.count == 1 && g.cars.isEmpty, "garage: earlier backups show up as not sorted")
        let awd = try g.addCar("AWD: blue/1", for: ma)
        try g.move(g.matchingUnsorted(ma), to: awd)
        check(g.unsorted.isEmpty && g.setups[awd.id]?.count == 1, "garage: matching backups move to the new car")
        let u1 = try g.save(ma, name: "RCP", car: awd), u2 = try g.save(ma, name: "RCP", car: awd)
        check(u1 != u2 && g.setups[awd.id]?.filter { !$0.automatic }.map(\.name) == ["RCP", "RCP 2"], "garage: the same name never overwrites a setup")
        check(g.match(ma)?.id == awd.id && g.match(real) == nil, "garage: a car is recognised when read again")
        _ = try g.addCar("Twin", for: ma)
        check(g.match(ma) == nil, "garage: two cars with the same id are not guessed")
        try g.rename(awd, to: "../Blue")
        let top = Set(try FileManager.default.contentsOfDirectory(atPath: tmp.path))
        check(g.cars.contains { $0.name == "../Blue" } && g.setups[awd.id]?.count == 3
              && top == ["Backups", "Garage"], "garage: renaming keeps everything, inside the garage folder")
        try g.move(g.setups[awd.id]!, to: Car(name: "x", kind: "MR-03 VE", idBlock: nil))
        check(g.setups[awd.id]?.count == 3, "garage: a setup cannot move to another car model")

        // The car.json that version 0.7 wrote for an older car
        let oldDir = tmp.appendingPathComponent("Garage/Old MR-04")
        try FileManager.default.createDirectory(at: oldDir, withIntermediateDirectories: true)
        try Data(#"{"id":"2C9BC94F-5769-42C1-99F7-348B282E566B","kind":"EVO2 (the car did not report its model)","name":"Old MR-04"}"#.utf8).write(to: oldDir.appendingPathComponent("car.json"))
        let dir8 = tmp.appendingPathComponent("Garage/From 0.8")
        try FileManager.default.createDirectory(at: dir8, withIntermediateDirectories: true)
        try Data(#"{"id":"2C9BC94F-5769-42C1-99F7-348B282E566C","kind":"EVO2, older firmware","name":"From 0.8"}"#.utf8).write(to: dir8.appendingPathComponent("car.json"))
        g.reload()
        check(g.cars.first { $0.name == "From 0.8" }?.kind == mr04.carName, "garage: a car saved by version 0.8 still belongs to its model")
        let oldCar = g.cars.first { $0.name == "Old MR-04" }!
        check(g.match(mr04) == nil && oldCar.kind == mr04.carName, "garage: a car saved by version 0.7 still belongs to its model")
        try g.learn(oldCar, from: mr04)
        check(g.match(mr04)?.name == "Old MR-04", "garage: once chosen, such a car is recognised next time")

        // Two real cars with firmware 11 send the same model reply, apart from the model itself
        var modded = mr04
        modded.blocks = ["info": "00 01 06 29 0b bd 10 70 17 11 00 00 00 00 00 5f",
                         "steering": "32 ff ff 0a 03 28 06 06 cf 07 52 ff ff ff e1 46 e1 46 a1 7a", "throttle": "04 32 14 5b 14 00 0a 12 0a 04 5a ff 80 c8 2f 4c"]
        check(modded.carName == "MR-04 EVO2" && modded.writable && modded.fields.allSatisfy { $0.locked || $0.allows(modded.value($0)!) }, "the real MR-04 EVO2 with firmware 11 is read and can be edited")
        var twin = modded; var os = modded.bytes("steering")!; os[18] = 0x82; os[19] = ~os.dropLast().reduce(0, &+); twin.blocks["steering"] = hex(os)
        var g9 = Garage(root: tmp.appendingPathComponent("nine"))
        let first = try g9.addCar("First", for: modded)
        check(g9.match(modded)?.id == first.id && g9.match(twin) == nil, "garage: a second MR-04 with firmware 11 is not taken for the first")
        let second = try g9.addCar("Second", for: twin)
        check(g9.match(modded)?.id == first.id && g9.match(twin)?.id == second.id, "garage: both are recognised once named")
        check(g9.match(try modded.applying(["Steering/Punch": 4, "Throttle/Starting punch": 30, "Throttle/Brake feeling": 80]))?.id == first.id, "garage: tuning does not hide a car")
        // A car saved before 0.9, with and without a saved setup
        _ = try g9.save(modded, name: "Start", car: first)
        for name in ["First", "Second"] {
            let url = g9.garageFolder.appendingPathComponent("\(name)/car.json")
            var c = try JSONDecoder().decode(Car.self, from: Data(contentsOf: url)); c.idBlock = modded.blocks["info"]
            try JSONEncoder().encode(c).write(to: url)
        }
        g9.reload()
        check(g9.match(modded)?.id == first.id, "garage: a car saved before 0.9 is recognised through its saved setup")
        check(g9.match(twin) == nil, "garage: without a saved setup it is asked for, not guessed")
        try g9.learn(g9.cars.first { $0.name == "Second" }!, from: twin)
        check(g9.match(twin)?.id == second.id, "garage: choosing it once is enough")

        // The match is only a suggestion
        let ask = Store(garage: Garage(root: tmp.appendingPathComponent("nine")))
        ask.showLive(modded)
        check(ask.liveCar == nil && ask.suggested?.name == "First", "a recognised car is suggested, not decided")
        ask.port = "/dev/none"; ask.edits = ["Steering/Punch": 9]; ask.write()
        check(!ask.busy, "nothing is written before the car is confirmed")
        ask.choose(ask.suggested!)
        check(ask.liveCar?.name == "First" && ask.suggested == nil, "confirming the car settles it")
        ask.showLive(modded); check(ask.liveCar?.name == "First", "reading the same car again does not ask again")
        ask.showLive(twin); check(ask.liveCar == nil && ask.suggested?.name == "Second", "another car asks again")

        // Sharing a setup file
        let mine = Store(garage: Garage(root: tmp.appendingPathComponent("nine")))
        mine.showLive(modded); mine.choose(first)
        let file2 = tmp.appendingPathComponent("From a friend.json")
        mine.export(to: file2)
        let sent = try String(contentsOf: file2, encoding: .utf8)
        let sentKeys = Set((try JSONSerialization.jsonObject(with: Data(sent.utf8)) as! [String: Any]).keys)
        check(!sent.contains("First") && sentKeys == ["blocks", "date", "model"], "an exported file holds the settings, not the car's name")
        mine.open(file2)
        check(mine.foreign?.backup == modded && mine.error == nil, "a shared file opens")
        let before = mine.garage.setups[first.id]?.count ?? 0
        mine.add(mine.foreign!, to: mine.garage.cars.first { $0.id == first.id }!)
        check(mine.garage.setups[first.id]?.count == before + 1 && mine.viewed?.name == "From a friend" && mine.foreign == nil, "a shared file can be kept in the garage")
        mine.open(file.deletingLastPathComponent().appendingPathComponent("ma030evo2_20261226.json"))
        mine.add(mine.foreign!, to: mine.garage.cars.first { $0.id == first.id }!)
        check(mine.error != nil && mine.garage.setups[first.id]?.count == before + 1, "a shared file for another model is refused")

        // Saving an unassigned backup creates a car and moves the source before asking for a setup name.
        for connected in [false, true] {
            let root = tmp.appendingPathComponent("save-unassigned-\(connected)")
            try Garage.automaticBackup(ma, in: root.appendingPathComponent("Backups"))
            let st = Store(garage: Garage(root: root))
            if connected { st.showLive(real) }
            st.selection = .setup(st.garage.unsorted[0].url)
            st.saveSetup()
            guard let create = st.prompt, case .newCar(thenSave: true) = create else {
                check(false, "saving an unassigned backup asks for a car")
                continue
            }
            st.finish(create, "AWD", includeOld: true)
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            guard let save = st.prompt, case .saveSetup = save, let car = st.garage.cars.first else {
                check(false, "creating the car asks for a setup name")
                continue
            }
            st.finish(save, "Track", includeOld: false)
            let setups = st.garage.setups[car.id] ?? []
            check(st.garage.unsorted.isEmpty && setups.contains { $0.automatic && $0.backup == ma }
                  && setups.contains { !$0.automatic && $0.name == "Track" && $0.backup == ma },
                  "the new car keeps the moved backup and a named copy (connected: \(connected))")
        }

        // Messages must not stretch the window (0.9 pushed everything out of view when a red message appeared)
        _ = NSApplication.shared
        for (what, text) in [("no message", nil), ("a message", ICSError.noAnswer.localizedDescription), ("a very long message", String(repeating: "A long message. ", count: 40))] as [(String, String?)] {
            for reading in [nil, ma] {
                let st = Store(garage: Garage(root: tmp.appendingPathComponent("nine")))
                if let reading { st.showLive(reading) }
                st.error = text; st.notice = text
                let h = NSHostingController(rootView: DetailView(store: st)).sizeThatFits(in: .zero).height
                check(h <= 700, "window content still fits with \(what), \(reading == nil ? "no car" : "car read") (needs \(Int(h)))")
            }
        }

        if CommandLine.arguments.count > 2 {   // pictures of the window, drawn off screen
            _ = NSApplication.shared
            var sg = Garage(root: tmp.appendingPathComponent("shot"))
            let blue = try sg.addCar("AWD blue", for: ma); _ = try sg.addCar("VE old", for: real)
            _ = try sg.save(ma, name: "Factory", car: blue)
            let rcp = try sg.save(ma.applying(["Steering/Power L": 40, "Steering/Punch": 8, "Throttle/Reverse timing": 17, "Throttle/Neutral brake": 10, "Throttle/Motor time constant": 30]), name: "RCP big track", car: blue)
            func shot(_ view: some View, _ w: CGFloat, _ h: CGFloat, _ name: String) throws {
                let host = NSHostingView(rootView: view.frame(width: w, height: h).background(Color(nsColor: .windowBackgroundColor)))
                let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.titled], backing: .buffered, defer: false)
                win.contentView = host
                RunLoop.main.run(until: Date().addingTimeInterval(0.8))
                let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2] + name + ".png"))
            }
            let store = Store(garage: sg); store.showLive(ma)
            store.live = try ma.applying(["Steering/Power L": 40, "Steering/Punch": 8]); store.fillFactory()
            try shot(HStack(spacing: 0) { Sidebar(store: store).frame(width: 220); DetailView(store: store) }, 1240, 900, "factory")
            store.showLive(ma); store.suggested.map(store.choose)
            store.edits = ["Throttle/Starting punch": 40, "Throttle/Motor time constant": 30, "Steering/Punch": 4, "Steering/Power L": 50]
            try shot(HStack(spacing: 0) { Sidebar(store: store).frame(width: 220); DetailView(store: store) }, 1240, 900, "live")
            store.edits = [:]; store.selection = .setup(rcp)
            try shot(HStack(spacing: 0) { Sidebar(store: store).frame(width: 220); DetailView(store: store) }, 1240, 900, "saved")
            store.showLive(mr04)
            let menu = NSHostingView(rootView: Sidebar(store: store).frame(width: 230, height: 500))
            let menuWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 230, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            menuWindow.contentView = menu
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            store.finish(.newCar(thenSave: false), "MR-04 box stock", includeOld: true)     // name it while the menu is on screen
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            let menuRep = menu.bitmapImageRepForCachingDisplay(in: menu.bounds)!
            menu.cacheDisplay(in: menu.bounds, to: menuRep)
            try menuRep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2] + "menu.png"))
            try shot(HStack(spacing: 0) { Sidebar(store: store).frame(width: 220); DetailView(store: store) }, 1240, 900, "mr04")
            store.showLive(ma)
            try shot(HStack(spacing: 0) { Sidebar(store: store).frame(width: 220); DetailView(store: store) }, 1240, 900, "confirm")
            let failed = Store(garage: sg); failed.error = ICSError.noAnswer.localizedDescription
            try shot(HStack(spacing: 0) { Sidebar(store: failed).frame(width: 220); DetailView(store: failed) }, 1240, 900, "error")
            try shot(WiringDrawing().padding(12), 594, 254, "wiring")
            try shot(GuideView(), 680, 1300, "guide")
            try shot(RiskNotice {}, 440, 270, "risk")
            store.open(file.deletingLastPathComponent().appendingPathComponent("ma030evo2_20261226.json"))
            try shot(HStack(spacing: 0) { Sidebar(store: store).frame(width: 220); DetailView(store: store) }, 1240, 900, "shared")
            store.showLive(real); store.suggested.map(store.choose)
            try shot(HStack(spacing: 0) { Sidebar(store: store).frame(width: 220); DetailView(store: store) }, 1240, 900, "ve")
            try shot(HelpView(name: "Reverse timing", help: ma.help(ma.fields.first { $0.name == "Reverse timing" }!)!), 330, 300, "help")
        }
        exit(failures == 0 ? 0 : 1)
    }
}
