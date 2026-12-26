// Draws the app icon: swiftc -parse-as-library Icon.swift -o /tmp/icon && /tmp/icon AppIcon.icns
import AppKit
import SwiftUI

struct IconView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.13, green: 0.42, blue: 0.96), Color(red: 0.04, green: 0.14, blue: 0.42)], startPoint: .top, endPoint: .bottom))
            ZStack {     // wheel
                Circle().fill(Color(white: 0.09))
                Circle().strokeBorder(Color(white: 0.24), lineWidth: 14).padding(22)
                Circle().fill(Color(white: 0.16)).padding(88)
                ForEach(0..<5) { i in Capsule().fill(Color(white: 0.93)).frame(width: 54, height: 178).offset(y: -92).rotationEffect(.degrees(Double(i) * 72)) }
                Circle().strokeBorder(Color(white: 0.93), lineWidth: 30).padding(84)
                Circle().fill(Color(white: 0.93)).frame(width: 118)
                Circle().fill(Color(red: 1, green: 0.55, blue: 0.1)).frame(width: 62)
            }.frame(width: 540, height: 540).offset(y: -70)
            VStack(spacing: 44) { slider(0.68); slider(0.3) }.frame(width: 600).offset(y: 292)
        }.frame(width: 824, height: 824).padding(100)
    }
    func slider(_ v: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.35)).frame(height: 24)
            Capsule().fill(Color(red: 1, green: 0.55, blue: 0.1)).frame(width: 600 * v, height: 24)
            Circle().fill(.white).frame(width: 70).shadow(color: .black.opacity(0.4), radius: 8, y: 4).offset(x: 600 * v - 35)
        }
    }
}

@main struct Icon {
    @MainActor static func main() throws {
        let set = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).iconset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: set) }
        for size in [16, 32, 128, 256, 512] { for scale in [1, 2] {
            let r = ImageRenderer(content: IconView()); r.scale = CGFloat(size * scale) / 1024
            let png = NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!
            try png.write(to: set.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
        } }
        let p = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", CommandLine.arguments[1]])
        p.waitUntilExit(); exit(p.terminationStatus)
    }
}
