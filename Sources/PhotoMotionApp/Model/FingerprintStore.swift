import Foundation
import SQLite3

/// Persistent on-disk database of per-photo fingerprints (dHash +
/// Apple Vision feature vector), so launching the app does not recompute
/// them for every photo every time:
///
///     ~/Library/Application Support/PhotoMotion/fingerprints.sqlite
///     key TEXT PRIMARY KEY, path TEXT, dhash INTEGER, vision BLOB,
///     byte_count INTEGER, mtime REAL, updated_at REAL
///
/// The key is `resolvedPath|fileSize|mtime`, so a changed file naturally
/// gets a fresh row. Rows are merged: saving a dHash preserves a stored
/// Vision vector and vice versa. All failures degrade to "compute it
/// again" — the database is a cache, never a single point of failure.
nonisolated final class FingerprintStore: @unchecked Sendable {
    static let shared = FingerprintStore()

    let url: URL
    private let lock = NSLock()
    private var db: OpaquePointer?

    struct Record: Equatable, Sendable {
        var dhash: UInt64?
        var vision: [Float]?
    }

    init(url: URL? = nil) {
        self.url = url ?? Self.defaultURL()
        try? FileManager.default.createDirectory(
            at: self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        openDatabase()
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("PhotoMotion/fingerprints.sqlite", isDirectory: false)
    }

    /// Stable lookup key for a file URL: resolved path + size + mtime.
    static func key(for url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = values?.fileSize ?? 0
        let mtime = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
        return "\(FolderScanner.dedupKey(url))|\(size)|\(Int(mtime))"
    }

    // MARK: - Reads

    func record(forKey key: String) -> Record? {
        lock.lock(); defer { lock.unlock() }
        guard let db else { return nil }
        let sql = "SELECT dhash, vision FROM fingerprints WHERE key = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, Self.transient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }

        var record = Record()
        if sqlite3_column_type(stmt, 0) == SQLITE_INTEGER {
            record.dhash = UInt64(bitPattern: sqlite3_column_int64(stmt, 0))
        }
        if sqlite3_column_type(stmt, 1) == SQLITE_BLOB, let blob = sqlite3_column_blob(stmt, 1) {
            let count = Int(sqlite3_column_bytes(stmt, 1))
            if count % MemoryLayout<Float>.size == 0 {
                let buffer = UnsafeRawBufferPointer(start: blob, count: count)
                record.vision = Array(buffer.bindMemory(to: Float.self))
            }
        }
        return record
    }

    func dhash(forKey key: String) -> UInt64? {
        record(forKey: key)?.dhash
    }

    func vision(forKey key: String) -> [Float]? {
        record(forKey: key)?.vision
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM fingerprints;", -1, &stmt, nil) == SQLITE_OK,
              let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    // MARK: - Writes

    func saveDhash(_ hash: UInt64, forKey key: String, path: String, byteCount: Int, mtime: TimeInterval) {
        execute(
            """
            INSERT INTO fingerprints(key, path, dhash, byte_count, mtime, updated_at)
            VALUES(?, ?, ?, ?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET
              path = excluded.path, dhash = excluded.dhash,
              byte_count = excluded.byte_count, mtime = excluded.mtime,
              updated_at = excluded.updated_at;
            """,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, key, -1, Self.transient)
                sqlite3_bind_text(stmt, 2, path, -1, Self.transient)
                sqlite3_bind_int64(stmt, 3, Int64(bitPattern: hash))
                sqlite3_bind_int64(stmt, 4, Int64(byteCount))
                sqlite3_bind_double(stmt, 5, mtime)
                sqlite3_bind_double(stmt, 6, Date().timeIntervalSince1970)
            }
        )
    }

    func saveVision(_ vector: [Float], forKey key: String, path: String, byteCount: Int, mtime: TimeInterval) {
        execute(
            """
            INSERT INTO fingerprints(key, path, vision, byte_count, mtime, updated_at)
            VALUES(?, ?, ?, ?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET
              path = excluded.path, vision = excluded.vision,
              byte_count = excluded.byte_count, mtime = excluded.mtime,
              updated_at = excluded.updated_at;
            """,
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, key, -1, Self.transient)
                sqlite3_bind_text(stmt, 2, path, -1, Self.transient)
                _ = vector.withUnsafeBytes { raw in
                    sqlite3_bind_blob(stmt, 3, raw.baseAddress, Int32(raw.count), Self.transient)
                }
                sqlite3_bind_int64(stmt, 4, Int64(byteCount))
                sqlite3_bind_double(stmt, 5, mtime)
                sqlite3_bind_double(stmt, 6, Date().timeIntervalSince1970)
            }
        )
    }

    func clearAll() {
        execute("DELETE FROM fingerprints;") { _ in }
    }

    // MARK: - SQLite plumbing

    private static let transient: sqlite3_destructor_type =
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func openDatabase() {
        lock.lock(); defer { lock.unlock() }
        guard sqlite3_open_v2(
            url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil
        ) == SQLITE_OK else { return }
        sqlite3_busy_timeout(db, 5000)
        var error: UnsafeMutablePointer<CChar>?
        sqlite3_exec(
            db,
            """
            CREATE TABLE IF NOT EXISTS fingerprints (
              key TEXT PRIMARY KEY,
              path TEXT NOT NULL,
              dhash INTEGER,
              vision BLOB,
              byte_count INTEGER NOT NULL DEFAULT 0,
              mtime REAL NOT NULL DEFAULT 0,
              updated_at REAL NOT NULL
            );
            """,
            nil, nil, &error
        )
        if let error { sqlite3_free(error) }
    }

    private func execute(_ sql: String, bind: (OpaquePointer) -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard let db else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        bind(stmt)
        _ = sqlite3_step(stmt)
    }
}

private extension URL {
    nonisolated var fileByteCountAndMtime: (Int, TimeInterval) {
        let values = try? resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return (values?.fileSize ?? 0, values?.contentModificationDate?.timeIntervalSince1970 ?? 0)
    }
}

extension FingerprintStore {
    /// Convenience: save computed fingerprints for a file URL.
    nonisolated func save(dhash: UInt64?, vision: [Float]?, for url: URL) {
        let key = Self.key(for: url)
        let (bytes, mtime) = url.fileByteCountAndMtime
        if let dhash {
            saveDhash(dhash, forKey: key, path: url.path, byteCount: bytes, mtime: mtime)
        }
        if let vision {
            saveVision(vision, forKey: key, path: url.path, byteCount: bytes, mtime: mtime)
        }
    }

    nonisolated func record(for url: URL) -> Record? {
        record(forKey: Self.key(for: url))
    }
}
