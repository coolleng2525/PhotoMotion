import Foundation
import ImageIO
import UniformTypeIdentifiers

/// How aggressively near-duplicate photos are collapsed to one representative.
/// The number is a Hamming distance over the 64-bit perceptual hash:
/// smaller = only near-identical images are removed.
nonisolated enum SimilarityDedup: String, CaseIterable, Identifiable, Sendable {
    case off
    case loose
    case standard
    case strict

    var id: String { rawValue }

    /// dHash Hamming-distance threshold (out of 64 bits).
    var threshold: Int {
        switch self {
        case .off: return 0
        case .loose: return 4
        case .standard: return 8
        case .strict: return 12
        }
    }

    /// Vision feature-print distance threshold. Calibrated on real photos:
    /// resized copy ≈ 0.40, center crop ≈ 0.60, unrelated ≈ 0.95+.
    var visionThreshold: Double {
        switch self {
        case .off: return 0
        case .loose: return 0.5
        case .standard: return 0.65
        case .strict: return 0.8
        }
    }

    var label: String {
        switch self {
        case .off: return "关闭去重"
        case .loose: return "宽松（仅几乎一样）"
        case .standard: return "标准"
        case .strict: return "严格（相似也去掉）"
        }
    }
}

/// Perceptual difference hash (dHash): the image is reduced to 9×8 gray,
/// each bit says whether a pixel is brighter than its right neighbour.
/// Same photo resized/recompressed/cropped slightly keeps a tiny Hamming
/// distance; different photos are far apart — exactly what we need to tell
/// “过于相似” images apart from merely related ones.
nonisolated enum PerceptualHash {
    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cache: [String: UInt64] = [:]  // guarded by cacheLock

    static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }

    /// dHash for any playlist item. Demo photos and unloadable files return
    /// nil, meaning “cannot judge” — the filter always keeps those.
    static func dHash(for item: PhotoItem) -> UInt64? {
        guard let url = item.url else { return nil }
        return dHash(forFileAt: url)
    }

    static func dHash(forFileAt url: URL) -> UInt64? {
        let key = cacheKey(for: url)
        cacheLock.lock()
        let hit = cache[key]
        cacheLock.unlock()
        if let hit { return hit }
        // Persistent DB hit: no recompute across launches.
        if let stored = FingerprintStore.shared.dhash(forKey: key) {
            cacheLock.lock()
            cache[key] = stored
            cacheLock.unlock()
            return stored
        }
        guard let hash = computeDHash(forFileAt: url) else { return nil }
        cacheLock.lock()
        cache[key] = hash
        cacheLock.unlock()
        FingerprintStore.shared.save(dhash: hash, vision: nil, for: url)
        return hash
    }

    private static func cacheKey(for url: URL) -> String {
        FingerprintStore.key(for: url)
    }

    private static func computeDHash(forFileAt url: URL) -> UInt64? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceThumbnailMaxPixelSize: 64,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return dHash(for: cg)
    }

    static func dHash(for cg: CGImage) -> UInt64? {
        let width = 9, height = 8
        // NOTE: bytesPerRow must be padded to a 16-byte stride. CoreGraphics
        // may write rows at an aligned stride regardless of the requested
        // 9-byte row, overflowing a tightly-sized buffer and corrupting the
        // heap (this caused EXC_BAD_ACCESS in objc_release at pool drain).
        // Allocate with stride padding plus slack, and read back via stride.
        let stride = 16
        let capacity = stride * height + 64
        let pixels = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        pixels.initialize(repeating: 0, count: capacity)
        defer {
            pixels.deinitialize(count: capacity)
            pixels.deallocate()
        }
        guard let context = CGContext(
            data: pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: stride,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        var hash: UInt64 = 0
        for y in 0..<height {
            for x in 0..<(width - 1) {
                hash <<= 1
                if pixels[y * stride + x] > pixels[y * stride + x + 1] {
                    hash |= 1
                }
            }
        }
        return hash
    }

    /// Quality score for choosing the representative of a similar cluster:
    /// more pixels wins first, then larger file size.
    static func qualityScore(for item: PhotoItem) -> (pixels: Int, bytes: Int) {
        if item.isDemo { return (1920 * 1200, 0) }
        guard let url = item.url else { return (0, 0) }
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        var pixels = 0
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int,
           let h = props[kCGImagePropertyPixelHeight] as? Int {
            pixels = w * h
        }
        return (pixels, bytes)
    }
}

/// Collapses near-duplicate photos, keeping the best-quality representative
/// of each cluster (in the position of its first occurrence).
nonisolated enum PerceptualDedup {
    /// dHash-only filter (kept for compatibility / fast path).
    static func deduplicate(
        _ items: [PhotoItem],
        threshold: Int,
        hashOf: @escaping (PhotoItem) -> UInt64? = { PerceptualHash.dHash(for: $0) },
        qualityOf: @escaping (PhotoItem) -> (pixels: Int, bytes: Int) = { PerceptualHash.qualityScore(for: $0) }
    ) -> (kept: [PhotoItem], removedCount: Int) {
        deduplicate(
            items,
            engine: .perceptual,
            dhashThreshold: threshold,
            visionThreshold: 0,
            fingerprintOf: { item in hashOf(item).map { ImageFingerprint(dhash: $0, vision: nil) } },
            qualityOf: qualityOf
        )
    }

    /// Engine-aware filter: perceptual, Vision AI, or hybrid fingerprints.
    static func deduplicate(
        _ items: [PhotoItem],
        engine: ImageJudgeEngine,
        dhashThreshold: Int,
        visionThreshold: Double,
        fingerprintOf: ((PhotoItem) -> ImageFingerprint?)? = nil,
        qualityOf: @escaping (PhotoItem) -> (pixels: Int, bytes: Int) = { PerceptualHash.qualityScore(for: $0) }
    ) -> (kept: [PhotoItem], removedCount: Int) {
        guard items.count > 1 else { return (items, 0) }

        guard dhashThreshold > 0 || visionThreshold > 0 else { return (items, 0) }
        let resolveFingerprint = fingerprintOf ?? { ImageFingerprintComputer.fingerprint(for: $0, engine: engine) }

        struct Representative {
            var item: PhotoItem
            var fingerprint: ImageFingerprint
            var quality: (pixels: Int, bytes: Int)
        }

        var representatives: [Representative] = []
        var unhashable: [PhotoItem] = []
        var removed = 0

        for item in items {
            guard let fingerprint = resolveFingerprint(item), !fingerprint.isEmpty else {
                unhashable.append(item)
                continue
            }
            let quality = qualityOf(item)
            if let index = representatives.firstIndex(where: {
                ImageFingerprintComputer.isSimilar(
                    $0.fingerprint, fingerprint,
                    engine: engine,
                    dhashThreshold: dhashThreshold,
                    visionThreshold: visionThreshold
                )
            }) {
                removed += 1
                let current = representatives[index].quality
                if quality > current {
                    representatives[index] = Representative(item: item, fingerprint: fingerprint, quality: quality)
                }
            } else {
                representatives.append(Representative(item: item, fingerprint: fingerprint, quality: quality))
            }
        }

        // Unhashable items (demos, broken files) are always kept, appended
        // in their original relative order is not critical for a playlist.
        return (representatives.map(\.item) + unhashable, removed)
    }
}
