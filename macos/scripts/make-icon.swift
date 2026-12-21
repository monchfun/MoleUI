import AppKit
import Foundation

// A small standalone icon generator. It deliberately does not use the official
// Mole logo: MoleUI is an unofficial interface and carries its own mark.

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift OUTPUT.icns\n".utf8))
    exit(2)
}
let outputURL = URL(fileURLWithPath: arguments[1])
let fileManager = FileManager.default
let temp = fileManager.temporaryDirectory.appendingPathComponent("MoleUIIcon-\(UUID().uuidString)")
let iconset = temp.appendingPathComponent("AppIcon.iconset")
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)

struct Entry {
    let name: String
    let pixels: Int
}

let entries: [Entry] = [
    .init(name: "icon_16x16.png", pixels: 16),
    .init(name: "icon_16x16@2x.png", pixels: 32),
    .init(name: "icon_32x32.png", pixels: 32),
    .init(name: "icon_32x32@2x.png", pixels: 64),
    .init(name: "icon_128x128.png", pixels: 128),
    .init(name: "icon_128x128@2x.png", pixels: 256),
    .init(name: "icon_256x256.png", pixels: 256),
    .init(name: "icon_256x256@2x.png", pixels: 512),
    .init(name: "icon_512x512.png", pixels: 512),
    .init(name: "icon_512x512@2x.png", pixels: 1024)
]

func drawIcon(pixels: Int) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else {
        throw NSError(domain: "MoleUI.icon", code: 1)
    }
    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let s = CGFloat(pixels)
    let bounds = NSRect(x: 0, y: 0, width: s, height: s)
    NSColor.clear.setFill()
    bounds.fill()

    let tile = NSBezierPath(roundedRect: bounds.insetBy(dx: s * 0.055, dy: s * 0.055),
                            xRadius: s * 0.205, yRadius: s * 0.205)
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.08, green: 0.29, blue: 0.27, alpha: 1),
        NSColor(calibratedRed: 0.035, green: 0.09, blue: 0.105, alpha: 1),
        NSColor(calibratedRed: 0.035, green: 0.045, blue: 0.06, alpha: 1)
    ], atLocations: [0.0, 0.56, 1.0], colorSpace: .deviceRGB)!
    gradient.draw(in: tile, angle: -55)

    // Soft light in the upper-right corner.
    let glow = NSBezierPath(ovalIn: NSRect(x: s * 0.50, y: s * 0.55, width: s * 0.56, height: s * 0.56))
    NSColor(calibratedRed: 0.24, green: 0.86, blue: 0.72, alpha: 0.17).setFill()
    glow.fill()

    let ringRect = NSRect(x: s * 0.19, y: s * 0.19, width: s * 0.62, height: s * 0.62)
    let ring = NSBezierPath(ovalIn: ringRect)
    ring.lineWidth = max(1.5, s * 0.022)
    NSColor(calibratedRed: 0.24, green: 0.86, blue: 0.72, alpha: 0.78).setStroke()
    ring.stroke()

    let dot = NSBezierPath(ovalIn: NSRect(x: s * 0.68, y: s * 0.535, width: s * 0.105, height: s * 0.105))
    NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.30, alpha: 1).setFill()
    dot.fill()

    // A bespoke rounded M: the only letter in the mark.
    let font = NSFont.systemFont(ofSize: s * 0.43, weight: .heavy)
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor(calibratedWhite: 0.97, alpha: 1),
        .kern: s * 0.005
    ]
    let text = NSAttributedString(string: "M", attributes: attributes)
    let size = text.size()
    text.draw(at: NSPoint(x: (s - size.width) / 2, y: (s - size.height) / 2 - s * 0.015))

    // Small underline/tunnel mouth.
    let bar = NSBezierPath(roundedRect: NSRect(x: s * 0.33, y: s * 0.205, width: s * 0.34, height: s * 0.026),
                           xRadius: s * 0.013, yRadius: s * 0.013)
    NSColor(calibratedRed: 0.24, green: 0.86, blue: 0.72, alpha: 0.9).setFill()
    bar.fill()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "MoleUI.icon", code: 2)
    }
    try data.write(to: iconset.appendingPathComponent(entries.first { $0.pixels == pixels }?.name ?? "icon.png"))
}

// Draw each distinct size once and copy to the duplicate @2x entries when
// needed; iconutil accepts identical files for those slots.
var generated: [Int: Data] = [:]
for entry in entries {
    let data: Data
    if let existing = generated[entry.pixels] {
        data = existing
    } else {
        try drawIcon(pixels: entry.pixels)
        data = try Data(contentsOf: iconset.appendingPathComponent(entry.name))
        generated[entry.pixels] = data
    }
    let destination = iconset.appendingPathComponent(entry.name)
    if !fileManager.fileExists(atPath: destination.path) {
        try data.write(to: destination)
    }
}

try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", outputURL.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else {
    throw NSError(domain: "MoleUI.icon", code: Int(process.terminationStatus))
}
try? fileManager.removeItem(at: temp)
print("Generated \(outputURL.path)")
