import Foundation
#if canImport(IOKit)
import IOKit
import IOKit.serial
#endif

struct Adapter: Equatable, Identifiable {
    let path: String, product: String?
    var id: String { path }
    var name: String {
        let port = path.replacingOccurrences(of: "/dev/cu.", with: "").replacingOccurrences(of: "/dev/", with: "")
        return product.map { "\($0) (\(port))" } ?? port
    }
}

#if canImport(IOKit)
/// Every serial port that belongs to a USB device, whatever chip or name it has. Bluetooth ports are left out.
func adapterPorts() -> [Adapter] {
    var found: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOSerialBSDServiceValue), &found) == KERN_SUCCESS else { return [] }
    defer { IOObjectRelease(found) }
    var list: [Adapter] = []
    while case let s = IOIteratorNext(found), s != 0 {
        defer { IOObjectRelease(s) }
        func above(_ key: String) -> Any? {
            IORegistryEntrySearchCFProperty(s, kIOServicePlane, key as CFString, kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        }
        guard above("idVendor") != nil,
              let path = IORegistryEntryCreateCFProperty(s, kIOCalloutDeviceKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String else { continue }
        list.append(Adapter(path: path, product: (above("USB Product Name") ?? above("kUSBProductString")) as? String))
    }
    return list.sorted { $0.path < $1.path }
}
#else
/// Every serial port that belongs to a USB device, whatever chip or name it has. Built-in ports are left out.
func adapterPorts(in folder: String = "/sys/class/tty") -> [Adapter] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    return names.sorted().compactMap { name in
        var dir = URL(fileURLWithPath: folder).appendingPathComponent(name).resolvingSymlinksInPath()
        while dir.path != "/" {   // the USB device is one of the folders above the port
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("idVendor").path) {
                let product = try? String(contentsOf: dir.appendingPathComponent("product"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
                return Adapter(path: "/dev/\(name)", product: product)
            }
            dir.deleteLastPathComponent()
        }
        return nil
    }
}
#endif

final class SerialPort {
    private let fd: Int32
    init(_ path: String) throws {
        fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            #if os(Linux)
            if errno == EACCES { throw ICSError.port("your user is not allowed to use it yet. See USB adapter in Help.") }
            #endif
            throw ICSError.port(String(cString: strerror(errno)))
        }
        var t = termios()
        guard tcgetattr(fd, &t) == 0 else { let e = errno; close(fd); throw ICSError.port(String(cString: strerror(e))) }
        cfmakeraw(&t)                                   // 8 data bits, no parity
        t.c_cflag &= ~(tcflag_t(CSTOPB) | tcflag_t(CRTSCTS))   // 1 stop bit, no flow control
        t.c_cflag |= tcflag_t(CREAD | CLOCAL)
        cfsetspeed(&t, speed_t(B9600))
        guard tcsetattr(fd, TCSANOW, &t) == 0 else { let e = errno; close(fd); throw ICSError.port(String(cString: strerror(e))) }
    }
    deinit { close(fd) }

    func ask(_ cmd: ReadCommand, timeout: TimeInterval = 1) throws -> [UInt8] {
        try exchange([cmd.byte], replyLength: cmd.length, timeout: timeout)
    }

    func exchange(_ message: [UInt8], replyLength: Int, timeout: TimeInterval) throws -> [UInt8] {
        tcflush(fd, TCIOFLUSH)
        guard write(fd, message, message.count) == message.count else { throw ICSError.port("sending failed. Is it still plugged in?") }
        var got: [UInt8] = []
        let end = Date().addingTimeInterval(timeout)
        while Date() < end && got.count < replyLength {
            var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&p, 1, 50) > 0 else { continue }
            var buf = [UInt8](repeating: 0, count: 256)
            let n = read(fd, &buf, buf.count)
            if n > 0 { got += buf[0..<n] }
            else if n == 0 || errno != EAGAIN { throw ICSError.port("it was disconnected.") }
        }
        return got
    }
}

func readCar(_ model: Model, port path: String, pause: TimeInterval = 0.5) throws -> Backup {
    try readCar(model, on: SerialPort(path), pause: pause)
}

/// Finds out which car type is connected, then reads it.
func readAnyCar(port path: String, pause: TimeInterval = 0.5) throws -> Backup {
    let port = try SerialPort(path)
    let model = try detect(on: port, pause: pause)
    Thread.sleep(forTimeInterval: pause)
    return try readCar(model, on: port, pause: pause)
}

/// Both car types answer the steering read command (C5), with a different length and check rule.
private func detect(on port: SerialPort, pause: TimeInterval) throws -> Model {
    var last: Error = ICSError.noAnswer
    for attempt in 0..<3 {
        if attempt > 0 { Thread.sleep(forTimeInterval: pause) }
        let reply = try port.exchange([0xC5], replyLength: 21, timeout: 0.6)
        for model in Model.allCases {
            guard let cmd = model.reads.first(where: { $0.byte == 0xC5 }), reply.count == cmd.length else { continue }
            do { _ = try payload(from: reply, cmd, model); return model } catch { last = error }
        }
        if reply.isEmpty { last = ICSError.silent }
        else if reply[0] != 0xC5 { last = ICSError.notEcho }
        else if reply.count == 1 { last = ICSError.noAnswer }
        else if !Model.allCases.contains(where: { m in m.reads.contains { $0.byte == 0xC5 && $0.length == reply.count } }) { last = ICSError.unknownCar(reply.count - 1) }
    }
    throw last
}

private func readCar(_ model: Model, on port: SerialPort, pause: TimeInterval) throws -> Backup {
    var blocks: [String: String] = [:]
    for cmd in model.reads {
        var last: Error?
        for _ in 0..<3 {
            do {
                blocks[cmd.block] = hex(try payload(from: port.ask(cmd, timeout: cmd.required ? 1 : 0.5), cmd, model))
                last = nil
            } catch { last = error }
            Thread.sleep(forTimeInterval: pause)
            if last == nil || (model == .ve && !cmd.required) { break }   // the EVO2 model reply decides the layout, so ask again
        }
        if let last, cmd.required { throw last }
    }
    return Backup(model: model, date: Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded()), blocks: blocks)
}

enum WriteOutcome {
    case verified(Backup)              // read back and exactly as intended
    case different(Backup)             // read back, but not as intended
    case unknown(String)               // could not be read back
}

/// Re-reads the car, saves that as a backup, writes only the blocks that change, then reads back.
/// Throws only while nothing has been written. A write is never repeated automatically.
func writeCar(shown: Backup, edits: Edits, port path: String, pause: TimeInterval = 0.8, ackTimeout: TimeInterval = 1.5,
              saveBackup: (Backup) throws -> Void) throws -> WriteOutcome {
    guard shown.writable else { throw ICSError.notWritable }
    let model = shown.model
    let port = try SerialPort(path)
    let now = try readCar(model, on: port, pause: pause)
    let main = ["steering", "throttle"]
    guard now.carName == shown.carName, now.evo2Version == shown.evo2Version, main.allSatisfy({ now.meaning($0) == shown.meaning($0) }) else { throw ICSError.carChanged }
    let target = try now.applying(edits)
    var messages: [[UInt8]] = []
    for (block, command) in [("steering", UInt8(0xD5)), ("throttle", UInt8(model == .ve ? 0xB5 : 0xD6))] where target.blocks[block] != now.blocks[block] {
        guard let body = target.bytes(block), let read = model.reads.first(where: { $0.block == block }) else { throw ICSError.badValue(block) }
        try validate(body, read, model)
        messages.append([command] + body)
    }
    guard !messages.isEmpty else { return .verified(now) }
    try saveBackup(now)

    var problem: String?
    for m in messages {
        do {
            let r = try port.exchange(m, replyLength: m.count + 1, timeout: ackTimeout)
            if r != m + [0x06] { problem = "The car did not confirm the write." }
        } catch { problem = error.localizedDescription }
        Thread.sleep(forTimeInterval: pause)
        if problem != nil { break }
    }
    do {
        let after = try readCar(model, on: port, pause: pause)
        return main.allSatisfy { after.meaning($0) == target.meaning($0) } ? .verified(after) : .different(after)
    } catch {
        return .unknown([problem, error.localizedDescription].compactMap { $0 }.joined(separator: " "))
    }
}
