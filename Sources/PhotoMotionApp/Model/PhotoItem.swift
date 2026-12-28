import Foundation

/// One photo in the playlist: either a real file, or a built-in demo image
/// (generated in-code, so the app can be previewed with an empty folder).
nonisolated struct PhotoItem: Identifiable, Hashable, Sendable {
    let id: String
    var url: URL?
    var title: String
    var demoSeed: Int?
    /// Original web URL when this photo came from an online theme search
    /// (the file itself is the local cache copy).
    var remoteURL: URL? = nil
    /// Attribution to show in the window overlay, e.g. "Unsplash · Jane".
    var credit: String? = nil
    var sourceName: String? = nil

    static func file(_ url: URL) -> PhotoItem {
        PhotoItem(id: url.path, url: url, title: url.deletingPathExtension().lastPathComponent)
    }

    static func demo(seed: Int, title: String) -> PhotoItem {
        PhotoItem(id: "demo-\(seed)", url: nil, title: title, demoSeed: seed)
    }

    var isDemo: Bool { demoSeed != nil }
}

enum DisplayMode: String, CaseIterable, Identifiable {
    case window
    case dynamicWallpaper
    case systemWallpaper

    var id: String { rawValue }

    var label: String {
        switch self {
        case .window: return "窗口"
        case .dynamicWallpaper: return "动态壁纸"
        case .systemWallpaper: return "系统壁纸"
        }
    }

    var icon: String {
        switch self {
        case .window: return "macwindow"
        case .dynamicWallpaper: return "photo.on.rectangle.angled"
        case .systemWallpaper: return "desktopcomputer"
        }
    }
}
