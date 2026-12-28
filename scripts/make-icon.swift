// Generates Resources/AppIcon.icns (gradient sky + sun + mountains).
// Run: swift scripts/make-icon.swift
import AppKit
import Foundation

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    defer { image.unlockFocus() }
    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    // Full-bleed square; macOS applies the rounded-corner mask itself.
    NSGradient(starting: NSColor(calibratedRed: 0.35, green: 0.25, blue: 0.60, alpha: 1),
               ending: NSColor(calibratedRed: 0.99, green: 0.62, blue: 0.38, alpha: 1))?
        .draw(in: rect, angle: -90)
    // Sun.
    NSColor(calibratedWhite: 1, alpha: 0.95).setFill()
    let sunR = size * 0.13
    NSBezierPath(ovalIn: NSRect(x: size * 0.50 - sunR, y: size * 0.58 - sunR, width: sunR * 2, height: sunR * 2)).fill()
    // Mountains.
    func ridge(base: CGFloat, amp: CGFloat, color: NSColor) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0, y: 0))
        path.line(to: NSPoint(x: 0, y: base))
        path.line(to: NSPoint(x: size * 0.28, y: base + amp))
        path.line(to: NSPoint(x: size * 0.48, y: base + amp * 0.25))
        path.line(to: NSPoint(x: size * 0.68, y: base + amp * 0.85))
        path.line(to: NSPoint(x: size, y: base + amp * 0.35))
        path.line(to: NSPoint(x: size, y: 0))
        path.close()
        color.setFill()
        path.fill()
    }
    ridge(base: size * 0.30, amp: size * 0.20, color: NSColor(calibratedRed: 0.42, green: 0.28, blue: 0.44, alpha: 1))
    ridge(base: size * 0.12, amp: size * 0.16, color: NSColor(calibratedRed: 0.20, green: 0.15, blue: 0.28, alpha: 1))
    return image
}

let fm = FileManager.default
let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
let root = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let iconset = root.appendingPathComponent("Resources/AppIcon.iconset", isDirectory: true)
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)

let sizes: [(name: String, pixels: CGFloat)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
for entry in sizes {
    let image = drawIcon(size: entry.pixels)
    guard let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff) else { continue }
    bitmap.size = NSSize(width: entry.pixels, height: entry.pixels)
    guard let png = bitmap.representation(using: .png, properties: [:]) else { continue }
    try png.write(to: iconset.appendingPathComponent(entry.name))
}
print("wrote \(iconset.path)")
