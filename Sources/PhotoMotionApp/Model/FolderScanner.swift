import Foundation

/// Pure folder-scanning logic (unit-testable, no UI/AppKit types involved
/// beyond Foundation URLs).
nonisolated enum FolderScanner {
    static let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "heic", "heif",
        "tiff", "tif", "bmp", "avif",
    ]

    static func isSupportedImage(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    /// Scan one folder. Hidden files (`.foo.jpg`) are skipped.
    static func scan(_ folder: URL, recursive: Bool) -> [URL] {
        let fm = FileManager.default
        guard let items = fm.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var result: [URL] = []
        for case let url as URL in items {
            let name = url.lastPathComponent
            if name.hasPrefix(".") { continue }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
            if values?.isDirectory == true {
                if !recursive { items.skipDescendants() }
                continue
            }
            if values?.isRegularFile == true, isSupportedImage(url) {
                result.append(url)
            }
        }
        return result.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    /// Expand a mix of dragged/picked files and folders into photo URLs,
    /// de-duplicated by path, folders in scan order.
    /// De-dup key: resolve symlinks so `/var/...` and `/private/var/...`
    /// spellings of the same file collapse into one entry.
    static func dedupKey(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    static func expand(_ urls: [URL], recursive: Bool) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in urls {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true {
                for found in scan(url, recursive: recursive)
                where seen.insert(dedupKey(found)).inserted {
                    result.append(found)
                }
            } else if isSupportedImage(url), seen.insert(dedupKey(url)).inserted {
                result.append(url)
            }
        }
        return result
    }
}
