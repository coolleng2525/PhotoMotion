import Foundation
import Testing
@testable import PhotoMotionApp

@MainActor
struct FolderScannerTests {
    private func makeFixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoMotionTests-\(UUID().uuidString)", isDirectory: true)
        let sub = root.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        for name in ["b.jpg", "A.PNG", "c.txt", ".hidden.jpg"] {
            try Data().write(to: root.appendingPathComponent(name))
        }
        try Data().write(to: sub.appendingPathComponent("d.heic"))
        return root
    }

    @Test("scan non-recursive skips subfolders, hidden, non-images")
    func scanNonRecursive() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let found = FolderScanner.scan(root, recursive: false).map(\.lastPathComponent)
        #expect(found == ["A.PNG", "b.jpg"])
    }

    @Test("scan recursive includes subfolders, sorted")
    func scanRecursive() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let found = FolderScanner.scan(root, recursive: true).map(\.lastPathComponent)
        #expect(found == ["A.PNG", "b.jpg", "d.heic"])
    }

    @Test("expand de-duplicates files and folders")
    func expandDedupes() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("b.jpg")
        let found = FolderScanner.expand([file, root, file], recursive: true)
        #expect(found.count == 3)
    }

    @Test("extension check is case-insensitive")
    func extensionCheck() {
        #expect(FolderScanner.isSupportedImage(URL(fileURLWithPath: "/tmp/x.JpEg")))
        #expect(!FolderScanner.isSupportedImage(URL(fileURLWithPath: "/tmp/x.mov")))
    }
}

@MainActor
struct KenBurnsTests {
    @Test("auto effect is deterministic per seed")
    func autoDeterministic() {
        for seed in 0..<8 {
            #expect(MotionSpec.spec(for: .auto, seed: seed) == MotionSpec.spec(for: .auto, seed: seed))
        }
    }

    @Test("fadeOnly never moves or scales")
    func fadeOnlyStill() {
        let spec = MotionSpec.spec(for: .fadeOnly, seed: 3)
        #expect(spec.scale(at: 0.5) == 1)
        #expect(spec.offset(at: 0.5, size: CGSize(width: 800, height: 600)) == .zero)
    }

    @Test("zoomIn grows monotonically")
    func zoomInGrows() {
        let spec = MotionSpec.spec(for: .zoomIn, seed: 0)
        #expect(spec.scale(at: 0) < spec.scale(at: 0.5))
        #expect(spec.scale(at: 0.5) < spec.scale(at: 1))
    }
}

@MainActor
struct SlideshowModelTests {
    @Test("advance wraps around the playlist")
    func advanceWraps() {
        let suite = UserDefaults(suiteName: "PhotoMotionTests-wraps")!
        suite.removePersistentDomain(forName: "PhotoMotionTests-wraps")
        let model = SlideshowModel(defaults: suite)
        model.useDemoPhotos()
        let count = model.photos.count
        #expect(count == 6)
        model.goTo(index: count - 1)
        model.advance()
        #expect(model.currentIndex == 0)
        model.advance()
        #expect(model.currentIndex == 1)
        model.goPrevious()
        #expect(model.currentIndex == 0)
    }
}
