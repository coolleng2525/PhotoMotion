import AppKit
import Foundation
import ImageIO

/// Downsampling image loader. Decoding a 6000px JPEG at full size for a
/// wallpaper-sized view wastes memory; `CGImageSource` thumbnails cap the
/// decode at a little above the on-screen size.
final class PhotoLoader: @unchecked Sendable {
    static let shared = PhotoLoader()

    private let cache = NSCache<NSString, NSImage>()
    private let lock = NSLock()

    init() {
        cache.countLimit = 24
        cache.totalCostLimit = 300 * 1024 * 1024
    }

    func image(for item: PhotoItem, maxPixel: CGFloat = 2560) -> NSImage? {
        if let seed = item.demoSeed {
            return DemoPhotos.image(seed: seed)
        }
        guard let url = item.url else { return nil }
        let key = "\(url.path)@\(Int(maxPixel))" as NSString
        lock.lock()
        let cached = cache.object(forKey: key)
        lock.unlock()
        if let cached { return cached }

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        lock.lock()
        cache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height)
        lock.unlock()
        return image
    }

    func thumbnail(for item: PhotoItem) -> NSImage? {
        image(for: item, maxPixel: 320)
    }

    func invalidate(url: URL) {
        lock.lock()
        for pixel in [320, 2560] {
            cache.removeObject(forKey: "\(url.path)@\(pixel)" as NSString)
        }
        lock.unlock()
    }
}
