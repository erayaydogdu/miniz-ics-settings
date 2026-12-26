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
        check(e.carName == "EVO2 (the car did not report its model)", "an EVO2 that does not report its model is not guessed")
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
        let c5 = WritableCar(ve); refused(c5, .notWritable, "an EVO2 that does not report its model is refused, nothing written") { try run(c5, [:], shown: e) }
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

        if CommandLine.arguments.count > 2 {   // picture of the window, drawn off screen
            _ = NSApplication.shared
            let store = Store(); store.load(file.deletingLastPathComponent().appendingPathComponent("ma030evo2_20261226.json"))
            store.isCar = true; store.source = "Read from the car"; store.edits = ["Throttle/Starting punch": 15]
            let root = ContentView(store: store)
            let host = NSHostingView(rootView: root.background(Color(nsColor: .windowBackgroundColor)))
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 820), styleMask: [.titled], backing: .buffered, defer: false)
            w.contentView = host
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        }
        exit(failures == 0 ? 0 : 1)
    }
}
