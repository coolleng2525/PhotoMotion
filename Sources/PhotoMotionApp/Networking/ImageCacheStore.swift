import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One downloaded image tracked in the on-disk cache index.
nonisolated struct CacheEntry: Codable, Hashable, Sendable {
    var key: String
    var remoteURLString: String
    var fileName: String
    var title: String
    var credit: String?
    var sourcePageString: String?
    var providerID: String
    var themeID: String
    var keywords: [String]
    var byteCount: Int
    var downloadedAt: Date
}

/// Local download cache for web photos:
///
///     <Caches>/PhotoMotionImages/<sha256(remoteURL)>.jpg
///     <Caches>/PhotoMotionImages/index.json
///
/// Cache-first: a theme applied while offline (or before any new search
/// returns) is served straight from here.
nonisolated final class ImageCacheStore: @unchecked Sendable {
    static let shared = ImageCacheStore()

    let baseURL: URL
    private let lock = NSLock()
    private var _entries: [String: CacheEntry] = [:]

    init(baseURL: URL? = nil) {
        self.baseURL = baseURL
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
                .appendingPathComponent("PhotoMotionImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.baseURL, withIntermediateDirectories: true)
        loadIndex()
    }

    // MARK: - Keys / paths

    nonisolated static func key(for remoteURL: URL) -> String {
        let digest = SHA256.hash(data: Data(remoteURL.absoluteString.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated func fileURL(forKey key: String, fileName: String? = nil) -> URL {
        if let fileName { return baseURL.appendingPathComponent(fileName) }
        return entry(forKey: key).map { baseURL.appendingPathComponent($0.fileName) }
            ?? baseURL.appendingPathComponent(key)
    }

    nonisolated func cachedFileURL(for remoteURL: URL) -> URL? {
        lock.lock(); defer { lock.unlock() }
        let key = Self.key(for: remoteURL)
        guard let entry = _entries[key] else { return nil }
        let url = baseURL.appendingPathComponent(entry.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    nonisolated func entry(forKey key: String) -> CacheEntry? {
        lock.lock(); defer { lock.unlock() }
        return _entries[key]
    }

    nonisolated var entries: [CacheEntry] {
        lock.lock(); defer { lock.unlock() }
        return Array(_entries.values)
    }

    nonisolated var totalBytes: Int {
        entries.reduce(0) { $0 + $1.byteCount }
    }

    nonisolated var count: Int { entries.count }

    /// Cached photos belonging to a theme (matched by theme id or any keyword).
    nonisolated func entries(for theme: PhotoTheme) -> [CacheEntry] {
        let keywords = Set(theme.keywords.map { $0.lowercased() })
        return entries
            .filter { entry in
                entry.themeID == theme.id
                    || !keywords.isDisjoint(with: entry.keywords.map { $0.lowercased() })
            }
            .sorted { $0.downloadedAt > $1.downloadedAt }
    }

    // MARK: - Store / prune / clear

    /// Validate + write image data for a remote photo. Throws on invalid image data.
    @discardableResult
    nonisolated func store(data: Data, remote: RemotePhoto, theme: PhotoTheme) throws -> CacheEntry {
        guard let type = CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType) else {
            throw SearchError.invalidImageData
        }
        let key = Self.key(for: remote.remoteURL)
        let ext = Self.cacheExtension(remoteURL: remote.remoteURL, imageType: type)
        let fileName = "\(key).\(ext)"
        let destination = baseURL.appendingPathComponent(fileName)
        try FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try data.write(to: destination, options: [.atomic])

        let entry = CacheEntry(
            key: key,
            remoteURLString: remote.remoteURL.absoluteString,
            fileName: fileName,
            title: remote.title,
            credit: remote.credit,
            sourcePageString: remote.sourcePageURL?.absoluteString,
            providerID: remote.providerID,
            themeID: theme.id,
            keywords: theme.keywords,
            byteCount: data.count,
            downloadedAt: Date()
        )
        lock.lock()
        _entries[key] = entry
        saveIndexLocked()
        lock.unlock()
        return entry
    }

    nonisolated static func cacheExtension(remoteURL: URL, imageType: CFString) -> String {
        let ext = remoteURL.pathExtension.lowercased().trimmingCharacters(in: .init(charactersIn: "?"))
        if ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "avif"]
            .contains(ext) {
            return ext == "jpeg" ? "jpg" : ext
        }
        if let utiExt = UTType(imageType as String)?.preferredFilenameExtension {
            return UTType(imageType as String) == .jpeg ? "jpg" : utiExt.lowercased()
        }
        return "jpg"
    }

    /// Evict oldest entries until within `maxBytes` (0 = unlimited).
    nonisolated func prune(maxBytes: Int) {
        guard maxBytes > 0 else { return }
        lock.lock(); defer { lock.unlock() }
        var total = _entries.values.reduce(0) { $0 + $1.byteCount }
        guard total > maxBytes else { return }
        let oldestFirst = _entries.values.sorted { $0.downloadedAt < $1.downloadedAt }
        for entry in oldestFirst where total > maxBytes {
            try? FileManager.default.removeItem(at: baseURL.appendingPathComponent(entry.fileName))
            _entries[entry.key] = nil
            total -= entry.byteCount
        }
        saveIndexLocked()
    }

    nonisolated func clearAll() {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: baseURL)
        try? FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        _entries = [:]
        saveIndexLocked()
    }

    // MARK: - Index persistence

    private nonisolated func loadIndex() {
        let url = baseURL.appendingPathComponent("index.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url),
              let decoded = try? decoder.decode([CacheEntry].self, from: data) else { return }
        _entries = Dictionary(uniqueKeysWithValues: decoded.map { ($0.key, $0) })
    }

    private nonisolated func saveIndexLocked() {
        let url = baseURL.appendingPathComponent("index.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(Array(_entries.values)) else { return }
        try? data.write(to: url, options: [.atomic])
    }
}
