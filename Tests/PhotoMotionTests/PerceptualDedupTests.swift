import AppKit
import Foundation
import Testing
@testable import PhotoMotionApp

@MainActor
struct PerceptualDedupTests {
    @Test("hamming distance counts differing bits")
    func hamming() {
        #expect(PerceptualHash.hammingDistance(0b1010, 0b1010) == 0)
        #expect(PerceptualHash.hammingDistance(0b1010, 0b1001) == 2)
        #expect(PerceptualHash.hammingDistance(0, UInt64.max) == 64)
    }

    private func item(_ id: String) -> PhotoItem {
        PhotoItem(id: id, url: nil, title: id)
    }

    @Test("similar photos collapse to the best-quality representative")
    func collapseKeepsBest() {
        // a/b/c are mutually similar (few bits apart); d is unrelated.
        let hashes: [String: UInt64] = [
            "a": 0b0000_0000,
            "b": 0b0000_0011, // 2 bits from a
            "c": 0b0000_0111, // 3 bits from a, but higher quality than a and b
            "d": 0b1111_1111_1111_1111_1111, // far from all
        ]
        let quality: [String: (pixels: Int, bytes: Int)] = [
            "a": (1000, 10), "b": (500, 5), "c": (4000, 40), "d": (800, 8),
        ]
        let result = PerceptualDedup.deduplicate(
            ["a", "b", "c", "d"].map(item),
            threshold: 8,
            hashOf: { hashes[$0.id] },
            qualityOf: { quality[$0.id]! }
        )
        #expect(result.kept.map(\.id) == ["c", "d"]) // c replaced a as representative
        #expect(result.removedCount == 2)
    }

    @Test("unrelated photos are all kept; unhashable items always kept")
    func unrelatedKept() {
        let hashes: [String: UInt64] = ["a": 0, "b": 0xFFFF_FFFF, "c": 0xFFFF]
        // c is 16 bits from a -> beyond a threshold of 8, so kept.
        let result = PerceptualDedup.deduplicate(
            ["a", "b", "c", "demo"].map(item),
            threshold: 8,
            hashOf: { hashes[$0.id] }, // demo -> nil
            qualityOf: { _ in (100, 1) }
        )
        #expect(Set(result.kept.map(\.id)) == ["a", "b", "c", "demo"])
        #expect(result.removedCount == 0)
    }

    @Test("threshold 0 (off) is a no-op")
    func thresholdZero() {
        let result = PerceptualDedup.deduplicate(
            ["a", "b"].map(item), threshold: 0,
            hashOf: { _ in 42 }, qualityOf: { _ in (1, 1) }
        )
        #expect(result.kept.count == 2)
        #expect(result.removedCount == 0)
    }

    @Test("sensitivity thresholds are ordered off < loose < standard < strict")
    func thresholdsOrdered() {
        #expect(SimilarityDedup.off.threshold == 0)
        #expect(SimilarityDedup.loose.threshold < SimilarityDedup.standard.threshold)
        #expect(SimilarityDedup.standard.threshold < SimilarityDedup.strict.threshold)
    }

    // MARK: - Real image hashing

    private func writePNG(_ url: URL, size: CGFloat, draw: (NSRect) -> Void) throws {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        draw(NSRect(x: 0, y: 0, width: size, height: size))
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "test", code: 1)
        }
        try png.write(to: url)
    }

    @Test("dHash: same gradient at different sizes hashes (near-)identical")
    func dHashResizedSame() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Dedup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let gradient: (NSRect) -> Void = { rect in
            NSGradient(starting: .black, ending: .white)?.draw(in: rect, angle: 0)
        }
        let small = dir.appendingPathComponent("small.png")
        let large = dir.appendingPathComponent("large.png")
        let reversed = dir.appendingPathComponent("reversed.png")
        try writePNG(small, size: 80, draw: gradient)
        try writePNG(large, size: 800, draw: gradient)
        try writePNG(reversed, size: 80) { rect in
            NSGradient(starting: .white, ending: .black)?.draw(in: rect, angle: 0)
        }

        let hSmall = PerceptualHash.dHash(forFileAt: small)
        let hLarge = PerceptualHash.dHash(forFileAt: large)
        let hReversed = PerceptualHash.dHash(forFileAt: reversed)
        #expect(hSmall != nil && hLarge != nil && hReversed != nil)
        #expect(PerceptualHash.hammingDistance(hSmall!, hLarge!) <= 2)
        #expect(PerceptualHash.hammingDistance(hSmall!, hReversed!) > 40)
    }

    @Test("vision distance is Euclidean and rejects mismatched vectors")
    func visionDistance() {
        #expect(VisionFingerprint.distance([0, 0], [3, 4]) == 5)
        #expect(VisionFingerprint.distance([1, 2], [1, 2]) == 0)
        #expect(VisionFingerprint.distance(nil, [1]) == .infinity)
        #expect(VisionFingerprint.distance([1], [1, 2]) == .infinity)
    }

    @Test("hybrid catches a cropped copy that dHash misses (far hash, close vision vector)")
    func hybridCatchesCrop() {
        let fps: [String: ImageFingerprint] = [
            "a": ImageFingerprint(dhash: 0, vision: [0, 0]),
            "b": ImageFingerprint(dhash: UInt64.max, vision: [0.3, 0]), // same photo, center crop
            "c": ImageFingerprint(dhash: 0xFFFF, vision: [1.2, 0]),     // different photo
        ]
        let result = PerceptualDedup.deduplicate(
            ["a", "b", "c"].map(item),
            engine: .hybrid, dhashThreshold: 8, visionThreshold: 0.65,
            fingerprintOf: { fps[$0.id] },
            qualityOf: { _ in (100, 1) }
        )
        #expect(result.kept.map(\.id) == ["a", "c"])
        #expect(result.removedCount == 1)
    }

    @Test("vision-only engine ignores dHash agreement when content differs")
    func visionOnlyIgnoresHash() {
        let fps: [String: ImageFingerprint] = [
            "a": ImageFingerprint(dhash: 7, vision: [0, 0]),
            "b": ImageFingerprint(dhash: 7, vision: [1.2, 0]), // same layout, different content
        ]
        let result = PerceptualDedup.deduplicate(
            ["a", "b"].map(item),
            engine: .vision, dhashThreshold: 8, visionThreshold: 0.65,
            fingerprintOf: { fps[$0.id] },
            qualityOf: { _ in (100, 1) }
        )
        #expect(result.kept.count == 2)
    }

    @Test("Vision feature print: resized copy is much closer than a flipped gradient")
    func visionRealImages() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Vision-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let small = dir.appendingPathComponent("small.png")
        let large = dir.appendingPathComponent("large.png")
        let reversed = dir.appendingPathComponent("reversed.png")
        try writePNG(small, size: 80) { r in NSGradient(starting: .black, ending: .white)?.draw(in: r, angle: 0) }
        try writePNG(large, size: 800) { r in NSGradient(starting: .black, ending: .white)?.draw(in: r, angle: 0) }
        try writePNG(reversed, size: 80) { r in NSGradient(starting: .white, ending: .black)?.draw(in: r, angle: 0) }

        guard let vSmall = VisionFingerprint.vector(forFileAt: small),
              let vLarge = VisionFingerprint.vector(forFileAt: large),
              let vReversed = VisionFingerprint.vector(forFileAt: reversed) else {
            return // Vision unavailable in this environment; nothing to assert.
        }
        #expect(!vSmall.isEmpty)
        #expect(VisionFingerprint.distance(vSmall, vLarge) < VisionFingerprint.distance(vSmall, vReversed))
    }

    @Test("SearchSettings decodes old payloads missing newer keys")
    func settingsBackwardCompatible() throws {
        let oldJSON = Data(#"{"defaultProviderRaw":"google","cacheMaxMB":100}"#.utf8)
        let decoded = try JSONDecoder().decode(SearchSettings.self, from: oldJSON)
        #expect(decoded.defaultProviderID == .google)
        #expect(decoded.cacheMaxMB == 100)
        #expect(decoded.similarityDedup == .standard) // new key falls back to default
        #expect(decoded.imageJudge == .hybrid) // judge also falls back to hybrid
        #expect(decoded.googleAPIKey.isEmpty)
    }
}
