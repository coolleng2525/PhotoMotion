import Foundation

/// API keys from a plain-text config file, so users can fill keys by
/// editing a file instead of the Settings UI:
///
///     ~/Library/Application Support/PhotoMotion/conf/photomotion.conf
///
/// Non-empty values there win over the Settings fields at search time.
/// The file is re-read on every search, so edits take effect without a
/// restart. Format: `KEY=value` lines, `#` comments allowed.
nonisolated enum APIKeysConf {
    struct Keys: Hashable, Sendable {
        var pixabayAPIKey = ""
        var googleAPIKey = ""
        var googleCX = ""
        var unsplashAccessKey = ""
    }

    static var primaryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("PhotoMotion/conf/photomotion.conf")
    }

    /// Searched in order: the Application Support conf, then
    /// ./conf/photomotion.conf relative to the working directory
    /// (handy for `swift run` inside the repo).
    static var candidateURLs: [URL] {
        [primaryURL, URL(fileURLWithPath: "conf/photomotion.conf")]
    }

    static func load() -> Keys {
        for url in candidateURLs where FileManager.default.fileExists(atPath: url.path) {
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                return parse(text)
            }
        }
        return Keys()
    }

    static func parse(_ text: String) -> Keys {
        var keys = Keys()
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces).uppercased()
            var value = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if value.count >= 2,
               (value.hasPrefix("\"") && value.hasSuffix("\""))
                || (value.hasPrefix("'") && value.hasSuffix("'")) {
                value = String(value.dropFirst().dropLast())
            }
            switch key {
            case "PIXABAY_API_KEY": keys.pixabayAPIKey = value
            case "GOOGLE_API_KEY": keys.googleAPIKey = value
            case "GOOGLE_CX": keys.googleCX = value
            case "UNSPLASH_ACCESS_KEY": keys.unsplashAccessKey = value
            default: break
            }
        }
        return keys
    }

    /// Copy of `settings` with any non-empty conf-file key applied on top.
    static func merged(into settings: SearchSettings) -> SearchSettings {
        merged(into: settings, keys: load())
    }

    static func merged(into settings: SearchSettings, keys: Keys) -> SearchSettings {
        var copy = settings
        if !keys.pixabayAPIKey.isEmpty { copy.pixabayAPIKey = keys.pixabayAPIKey }
        if !keys.googleAPIKey.isEmpty { copy.googleAPIKey = keys.googleAPIKey }
        if !keys.googleCX.isEmpty { copy.googleCX = keys.googleCX }
        if !keys.unsplashAccessKey.isEmpty { copy.unsplashAccessKey = keys.unsplashAccessKey }
        return copy
    }
}
