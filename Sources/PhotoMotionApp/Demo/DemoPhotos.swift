import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Built-in demo photos, drawn in code (gradient sky, sun/moon, mountain
/// silhouettes) so a first launch shows a lively slideshow with no folder
/// imported yet. Deterministic per seed. Pure CoreGraphics/CoreText so the
/// same drawing feeds macOS (NSImage) and iOS (UIImage) via PlatformImage.
enum DemoPhotos {
    static let titles = ["晨光山峦", "湖畔黄昏", "城市霓虹", "樱粉小径", "星空露营", "海边日出"]

    private typealias RGBA = (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat)
    private struct Palette { let top, mid, bottom, sun, far, near: RGBA }

    // (top, mid, bottom, sun, far mountains, near mountains) per seed
    private static let palettes: [Palette] = [
        Palette(top: (0.98, 0.62, 0.35, 1), mid: (0.99, 0.82, 0.55, 1), bottom: (0.55, 0.35, 0.30, 1),
                sun: (1, 1, 1, 0.95), far: (0.45, 0.30, 0.38, 1), near: (0.22, 0.16, 0.24, 1)),
        Palette(top: (0.35, 0.25, 0.55, 1), mid: (0.85, 0.45, 0.45, 1), bottom: (0.98, 0.70, 0.40, 1),
                sun: (0.40, 0.85, 1.0, 0.9), far: (0.30, 0.22, 0.40, 1), near: (0.13, 0.11, 0.22, 1)),
        Palette(top: (0.07, 0.08, 0.20, 1), mid: (0.16, 0.15, 0.38, 1), bottom: (0.10, 0.12, 0.28, 1),
                sun: (0.40, 0.85, 1.0, 0.9), far: (0.08, 0.08, 0.18, 1), near: (0.04, 0.04, 0.10, 1)),
        Palette(top: (0.99, 0.75, 0.82, 1), mid: (0.99, 0.88, 0.88, 1), bottom: (0.55, 0.45, 0.55, 1),
                sun: (1, 1, 1, 0.9), far: (0.65, 0.45, 0.60, 1), near: (0.32, 0.24, 0.38, 1)),
        Palette(top: (0.03, 0.04, 0.14, 1), mid: (0.08, 0.10, 0.28, 1), bottom: (0.20, 0.22, 0.42, 1),
                sun: (1, 1, 1, 1), far: (0.10, 0.10, 0.22, 1), near: (0.05, 0.05, 0.12, 1)),
        Palette(top: (0.45, 0.65, 0.95, 1), mid: (0.98, 0.85, 0.60, 1), bottom: (0.99, 0.70, 0.50, 1),
                sun: (1, 1, 1, 0.95), far: (0.35, 0.55, 0.70, 1), near: (0.15, 0.32, 0.45, 1)),
    ]

    static func makeDemoPhotos() -> [PhotoItem] {
        titles.enumerated().map { PhotoItem.demo(seed: $0.offset, title: $0.element) }
    }

    private static let cachedCGImages: [CGImage] = (0..<palettes.count).map { drawCGImage(seed: $0) }

    static func image(seed: Int) -> PlatformImage {
        PlatformImage.fromCGImage(cgImage(seed: seed))
    }

    static func cgImage(seed: Int) -> CGImage {
        let index = ((seed % cachedCGImages.count) + cachedCGImages.count) % cachedCGImages.count
        return cachedCGImages[index]
    }

    private static func color(_ c: RGBA) -> CGColor {
        CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [c.r, c.g, c.b, c.a])!
    }

    private static func drawCGImage(seed: Int) -> CGImage {
        let width = 1920, height = 1200
        let space = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let palette = palettes[((seed % palettes.count) + palettes.count) % palettes.count]

        // Sky gradient (top -> bottom).
        if let gradient = CGGradient(colorsSpace: space, colors: [color(palette.top), color(palette.bottom)] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: CGPoint(x: 0, y: 0), options: [])
        }

        // Sun / moon disc (position varies per seed).
        let sunX = CGFloat(width) * (0.22 + 0.11 * CGFloat(seed % 5))
        let sunY = CGFloat(height) * (0.62 - 0.05 * CGFloat(seed % 3))
        ctx.setFillColor(color(palette.sun))
        ctx.fillEllipse(in: CGRect(x: sunX - 70, y: sunY - 70, width: 140, height: 140))

        // Stars for the night palettes (seeds 2 and 4).
        if seed == 2 || seed == 4 {
            ctx.setFillColor(CGColor(gray: 1, alpha: 0.85))
            for i in 0..<90 {
                let x = CGFloat(((i * 173 + seed * 311) % 1800) + 60)
                let y = CGFloat(((i * 271 + seed * 197) % 650) + 420)
                let r: CGFloat = (i % 3 == 0) ? 3.2 : 1.8
                ctx.fill(CGRect(x: x, y: y, width: r, height: r))
            }
        }

        // Two mountain ridges.
        ridge(in: ctx, color: palette.far, baseY: CGFloat(height) * 0.28, amp: 150, seed: seed)
        ridge(in: ctx, color: palette.near, baseY: CGFloat(height) * 0.10, amp: 110, seed: seed + 7)

        // Title, bottom-left.
        let title = titles[((seed % titles.count) + titles.count) % titles.count]
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 44, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: CGColor(gray: 1, alpha: 0.92),
        ]
        let attributed = NSAttributedString(string: title, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attributed as CFAttributedString)
        ctx.textPosition = CGPoint(x: 56, y: 44)
        CTLineDraw(line, ctx)

        return ctx.makeImage()!
    }

    private static func ridge(in ctx: CGContext, color fill: RGBA, baseY: CGFloat, amp: CGFloat, seed: Int) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: 0, y: baseY))
        let peaks = 7
        for i in 1...peaks {
            let x = 1920 * CGFloat(i) / CGFloat(peaks + 1)
            let jitter = CGFloat(((i * 37 + seed * 53) % 100) - 50) / 50.0
            let y = baseY + amp * (0.45 + 0.55 * abs(jitter)) * (i % 2 == 0 ? 1.0 : 0.55)
            path.addLine(to: CGPoint(x: x, y: y))
            let midX = x + 1920 / CGFloat(peaks + 1) / 2
            path.addLine(to: CGPoint(x: midX, y: baseY + amp * 0.18))
        }
        path.addLine(to: CGPoint(x: 1920, y: baseY))
        path.addLine(to: CGPoint(x: 1920, y: 0))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(color(fill))
        ctx.fillPath()
    }

    /// Export a demo image as a PNG file (needed by the macOS system-wallpaper
    /// mode, which only accepts file URLs).
    static func writeTempPNG(seed: Int) -> URL? {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoMotionDemo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("demo-\(seed).png")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cgImage(seed: seed), nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return url
    }
}
