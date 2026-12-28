import Foundation
import ImageIO
import Vision

/// Which judge decides that two photos are “过于相似”:
/// - `.perceptual`: dHash only (fast, pixel-layout based)
/// - `.vision`: Apple Vision feature prints only — the on-device neural
///   model that ships with macOS (no download, no key, runs locally)
/// - `.hybrid`: either signal firing counts as similar (recommended)
enum ImageJudgeEngine: String, CaseIterable, Identifiable, Sendable {
    case perceptual
    case vision
    case hybrid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .perceptual: return "感知指纹（快）"
        case .vision: return "Apple Vision AI（本机神经网络）"
        case .hybrid: return "混合 · AI + 指纹（推荐）"
        }
    }
}

/// Fingerprints of one photo under both judges (either may be nil).
nonisolated struct ImageFingerprint: Sendable {
    var dhash: UInt64?
    var vision: [Float]?

    var isEmpty: Bool { dhash == nil && vision == nil }
}

/// On-device AI image fingerprints via Vision's
/// `VNGenerateImageFeaturePrintRequest` — the same feature-print technology
/// Apple uses for visual search. Empirically on real photos (calibration
/// runs): same image resized ≈ 0.40 distance, center-cropped ≈ 0.60,
/// unrelated photos ≈ 0.95–1.21. That semantic distance catches crops and
/// re-edits that pixel hashes miss.
nonisolated enum VisionFingerprint {
    nonisolated(unsafe) private static var cache: [String: [Float]] = [:]
    private static let cacheLock = NSLock()

    static func vector(forFileAt url: URL) -> [Float]? {
        let key = FingerprintStore.key(for: url)
        cacheLock.lock()
        let hit = cache[key]
        cacheLock.unlock()
        if let hit { return hit }
        // Persistent DB hit: no recompute across launches.
        if let stored = FingerprintStore.shared.vision(forKey: key) {
            cacheLock.lock()
            cache[key] = stored
            cacheLock.unlock()
            return stored
        }
        guard let vector = computeVector(forFileAt: url) else { return nil }
        cacheLock.lock()
        cache[key] = vector
        cacheLock.unlock()
        FingerprintStore.shared.save(dhash: nil, vision: vector, for: url)
        return vector
    }

    private static func computeVector(forFileAt url: URL) -> [Float]? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceThumbnailMaxPixelSize: 512,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return vector(for: cg)
    }

    static func vector(for cg: CGImage) -> [Float]? {
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observation = request.results?.first as? VNFeaturePrintObservation,
              observation.elementType == .float,
              observation.data.count == observation.elementCount * MemoryLayout<Float>.size else { return nil }
        return observation.data.withUnsafeBytes { raw in
            Array(UnsafeRawBufferPointer(start: raw.baseAddress, count: raw.count).bindMemory(to: Float.self))
        }
    }

    /// Euclidean distance between two feature prints; `.infinity` when the
    /// vectors are missing or incompatible.
    static func distance(_ a: [Float]?, _ b: [Float]?) -> Double {
        guard let a, let b, a.count == b.count, !a.isEmpty else { return .infinity }
        var sum: Double = 0
        for i in a.indices {
            let d = Double(a[i] - b[i])
            sum += d * d
        }
        return sum.squareRoot()
    }
}

nonisolated enum ImageFingerprintComputer {
    static func fingerprint(for item: PhotoItem, engine: ImageJudgeEngine) -> ImageFingerprint? {
        guard let url = item.url else { return nil }
        var fp = ImageFingerprint()
        switch engine {
        case .perceptual:
            fp.dhash = PerceptualHash.dHash(forFileAt: url)
        case .vision:
            fp.vision = VisionFingerprint.vector(forFileAt: url)
        case .hybrid:
            fp.dhash = PerceptualHash.dHash(forFileAt: url)
            fp.vision = VisionFingerprint.vector(forFileAt: url)
        }
        return fp.isEmpty ? nil : fp
    }

    static func isSimilar(
        _ a: ImageFingerprint,
        _ b: ImageFingerprint,
        engine: ImageJudgeEngine,
        dhashThreshold: Int,
        visionThreshold: Double
    ) -> Bool {
        switch engine {
        case .perceptual:
            guard let x = a.dhash, let y = b.dhash else { return false }
            return PerceptualHash.hammingDistance(x, y) <= dhashThreshold
        case .vision:
            guard let x = a.vision, let y = b.vision else { return false }
            return VisionFingerprint.distance(x, y) <= visionThreshold
        case .hybrid:
            if let x = a.dhash, let y = b.dhash,
               PerceptualHash.hammingDistance(x, y) <= dhashThreshold {
                return true
            }
            if let x = a.vision, let y = b.vision,
               VisionFingerprint.distance(x, y) <= visionThreshold {
                return true
            }
            return false
        }
    }
}
