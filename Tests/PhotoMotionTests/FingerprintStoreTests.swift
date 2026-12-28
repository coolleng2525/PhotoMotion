import Foundation
import Testing
@testable import PhotoMotionApp

@MainActor
struct FingerprintStoreTests {
    private func tempStore() -> FingerprintStore {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoMotionFP-\(UUID().uuidString).sqlite")
        return FingerprintStore(url: url)
    }

    @Test("dhash and vision round-trip through the database")
    func roundTrip() {
        let store = tempStore()
        let file = URL(fileURLWithPath: "/tmp/some/photo.jpg")
        store.save(dhash: 0xDEAD_BEEF_CAFE_F00D, vision: nil, for: file)
        store.save(dhash: nil, vision: [1.5, -2.25, 3.0], for: file)

        let record = store.record(for: file)
        #expect(record?.dhash == 0xDEAD_BEEF_CAFE_F00D)
        #expect(record?.vision == [1.5, -2.25, 3.0])
        #expect(store.count == 1) // merged into one row, not two
    }

    @Test("data persists across store instances (reopen same file)")
    func persistenceAcrossInstances() {
        let first = tempStore()
        let file = URL(fileURLWithPath: "/tmp/some/other.png")
        first.save(dhash: 42, vision: [9, 8, 7], for: file)

        let reopened = FingerprintStore(url: first.url)
        #expect(reopened.count == 1)
        #expect(reopened.dhash(forKey: FingerprintStore.key(for: file)) == 42)
        #expect(reopened.vision(forKey: FingerprintStore.key(for: file)) == [9, 8, 7])
    }

    @Test("changed file (different size) misses the old row")
    func changedFileMisses() throws {
        let store = tempStore()
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FPKey-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.jpg")
        try Data(repeating: 1, count: 100).write(to: file)
        store.save(dhash: 7, vision: nil, for: file)
        #expect(store.dhash(forKey: FingerprintStore.key(for: file)) == 7)

        try Data(repeating: 2, count: 200).write(to: file) // size changes -> new key
        // Fresh URL instance: resource values are cached per URL object.
        let fresh = URL(fileURLWithPath: file.path)
        #expect(store.dhash(forKey: FingerprintStore.key(for: fresh)) == nil)
    }

    @Test("clearAll empties the database")
    func clear() {
        let store = tempStore()
        let file = URL(fileURLWithPath: "/tmp/x.jpg")
        store.save(dhash: 1, vision: [1], for: file)
        #expect(store.count == 1)
        store.clearAll()
        #expect(store.count == 0)
        #expect(store.record(for: file) == nil)
    }

    @Test("key uses resolved path + size + mtime")
    func keyFormat() {
        let url = URL(fileURLWithPath: "/var/tmp/photo.jpg")
        let key = FingerprintStore.key(for: url)
        #expect(key.contains("/private/var/tmp/photo.jpg") || key.contains("photo.jpg"))
        #expect(key.components(separatedBy: "|").count == 3)
    }
}
