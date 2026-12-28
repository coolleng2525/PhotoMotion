import AppKit
import Foundation

/// Built-in demo photos, drawn in code (gradient sky, sun/moon, mountain
/// silhouettes) so a first launch shows a lively slideshow with no folder
/// imported yet. Deterministic per seed.
enum DemoPhotos {
    static let titles = ["晨光山峦", "湖畔黄昏", "城市霓虹", "樱粉小径", "星空露营", "海边日出"]

    // (top, mid, bottom, sun, far mountains, near mountains) per seed
    private static let palettes: [(NSColor, NSColor, NSColor, NSColor, NSColor, NSColor)] = [
        (NSColor(calibratedRed: 0.98, green: 0.62, blue: 0.35, alpha: 1),
         NSColor(calibratedRed: 0.99, green: 0.82, blue: 0.55, alpha: 1),
         NSColor(calibratedRed: 0.55, green: 0.35, blue: 0.30, alpha: 1),
         NSColor(calibratedWhite: 1.0, alpha: 0.95),
         NSColor(calibratedRed: 0.45, green: 0.30, blue: 0.38, alpha: 1),
         NSColor(calibratedRed: 0.22, green: 0.16, blue: 0.24, alpha: 1)),
        (NSColor(calibratedRed: 0.35, green: 0.25, blue: 0.55, alpha: 1),
         NSColor(calibratedRed: 0.85, green: 0.45, blue: 0.45, alpha: 1),
         NSColor(calibratedRed: 0.98, green: 0.70, blue: 0.40, alpha: 1),
         NSColor(calibratedWhite: 1.0, alpha: 0.9),
         NSColor(calibratedRed: 0.30, green: 0.22, blue: 0.40, alpha: 1),
         NSColor(calibratedRed: 0.13, green: 0.11, blue: 0.22, alpha: 1)),
        (NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.20, alpha: 1),
         NSColor(calibratedRed: 0.16, green: 0.15, blue: 0.38, alpha: 1),
         NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.28, alpha: 1),
         NSColor(calibratedRed: 0.40, green: 0.85, blue: 1.0, alpha: 0.9),
         NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.18, alpha: 1),
         NSColor(calibratedRed: 0.04, green: 0.04, blue: 0.10, alpha: 1)),
        (NSColor(calibratedRed: 0.99, green: 0.75, blue: 0.82, alpha: 1),
         NSColor(calibratedRed: 0.99, green: 0.88, blue: 0.88, alpha: 1),
         NSColor(calibratedRed: 0.55, green: 0.45, blue: 0.55, alpha: 1),
         NSColor(calibratedWhite: 1.0, alpha: 0.9),
         NSColor(calibratedRed: 0.65, green: 0.45, blue: 0.60, alpha: 1),
         NSColor(calibratedRed: 0.32, green: 0.24, blue: 0.38, alpha: 1)),
        (NSColor(calibratedRed: 0.03, green: 0.04, blue: 0.14, alpha: 1),
         NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.28, alpha: 1),
         NSColor(calibratedRed: 0.20, green: 0.22, blue: 0.42, alpha: 1),
         NSColor(calibratedWhite: 0.95, alpha: 1),
         NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.22, alpha: 1),
         NSColor(calibratedRed: 0.05, green: 0.05, blue: 0.12, alpha: 1)),
        (NSColor(calibratedRed: 0.45, green: 0.65, blue: 0.95, alpha: 1),
         NSColor(calibratedRed: 0.98, green: 0.85, blue: 0.60, alpha: 1),
         NSColor(calibratedRed: 0.99, green: 0.70, blue: 0.50, alpha: 1),
         NSColor(calibratedWhite: 1.0, alpha: 0.95),
         NSColor(calibratedRed: 0.35, green: 0.55, blue: 0.70, alpha: 1),
         NSColor(calibratedRed: 0.15, green: 0.32, blue: 0.45, alpha: 1)),
    ]

    static func makeDemoPhotos() -> [PhotoItem] {
        titles.enumerated().map { PhotoItem.demo(seed: $0.offset, title: $0.element) }
    }

    private static let cachedImages: [NSImage] = (0..<palettes.count).map { drawImage(seed: $0) }

    static func image(seed: Int) -> NSImage {
        let index = ((seed % cachedImages.count) + cachedImages.count) % cachedImages.count
        return cachedImages[index]
    }

    private static func drawImage(seed: Int) -> NSImage {
        let size = NSSize(width: 1920, height: 1200)
        let palette = palettes[((seed % palettes.count) + palettes.count) % palettes.count]
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }

        // Sky gradient.
        NSGradient(starting: palette.0, ending: palette.2)?.draw(in: NSRect(origin: .zero, size: size), angle: -90)
        _ = palette.1 // mid tone kept in the palette for future multi-stop gradients

        // Sun / moon disc (position varies per seed).
        let sunX = size.width * (0.22 + 0.11 * CGFloat(seed % 5))
        let sunY = size.height * (0.62 - 0.05 * CGFloat(seed % 3))
        palette.3.setFill()
        NSBezierPath(ovalIn: NSRect(x: sunX - 70, y: sunY - 70, width: 140, height: 140)).fill()

        // Stars for the night palettes (seeds 2 and 4).
        if seed == 2 || seed == 4 {
            NSColor(calibratedWhite: 1, alpha: 0.85).setFill()
            for i in 0..<90 {
                let x = CGFloat(((i * 173 + seed * 311) % 1800) + 60)
                let y = CGFloat(((i * 271 + seed * 197) % 650) + 420)
                let r: CGFloat = (i % 3 == 0) ? 3.2 : 1.8
                NSRect(x: x, y: y, width: r, height: r).fill()
            }
        }

        // Two mountain ridges.
        ridge(color: palette.4, baseY: size.height * 0.28, amp: 150, seed: seed)
        ridge(color: palette.5, baseY: size.height * 0.10, amp: 110, seed: seed + 7)

        // Title, bottom-left.
        let title = titles[((seed % titles.count) + titles.count) % titles.count]
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 44, weight: .semibold),
            .foregroundColor: NSColor(calibratedWhite: 1, alpha: 0.92),
        ]
        title.draw(at: NSPoint(x: 56, y: 44), withAttributes: attrs)
        return image
    }

    private static func ridge(color: NSColor, baseY: CGFloat, amp: CGFloat, seed: Int) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0, y: 0))
        path.line(to: NSPoint(x: 0, y: baseY))
        let peaks = 7
        for i in 1...peaks {
            let x = 1920 * CGFloat(i) / CGFloat(peaks + 1)
            let jitter = CGFloat(((i * 37 + seed * 53) % 100) - 50) / 50.0
            let y = baseY + amp * (0.45 + 0.55 * abs(jitter)) * (i % 2 == 0 ? 1.0 : 0.55)
            path.line(to: NSPoint(x: x, y: y))
            let midX = x + 1920 / CGFloat(peaks + 1) / 2
            path.line(to: NSPoint(x: midX, y: baseY + amp * 0.18))
        }
        path.line(to: NSPoint(x: 1920, y: baseY))
        path.line(to: NSPoint(x: 1920, y: 0))
        path.close()
        color.setFill()
        path.fill()
    }

    /// Export a demo image as a PNG file (needed by the system-wallpaper mode,
    /// which only accepts file URLs).
    static func writeTempPNG(seed: Int) -> URL? {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoMotionDemo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("demo-\(seed).png")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        guard let tiff = image(seed: seed).tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        try? png.write(to: url)
        return url
    }
}
