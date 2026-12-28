import Foundation

/// A searchable theme: user-editable name (“大海”) + one or more search
/// keywords (“ocean, sunset, sea”) + how many photos to pull + which
/// provider to use. Configured from the 主题 menu / Settings window.
nonisolated struct PhotoTheme: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    /// Keywords as typed in the Settings field: comma /，/、 separated.
    var keywordsText: String
    var imageCount: Int = 24
    /// SearchProviderID raw value; nil = follow the global default.
    var providerRaw: String?

    init(id: String = UUID().uuidString, name: String, keywordsText: String, imageCount: Int = 24, providerRaw: String? = nil) {
        self.id = id
        self.name = name
        self.keywordsText = keywordsText
        self.imageCount = imageCount
        self.providerRaw = providerRaw
    }

    var keywords: [String] {
        keywordsText
            .components(separatedBy: CharacterSet(charactersIn: ",，、\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var providerID: SearchProviderID {
        providerRaw.flatMap(SearchProviderID.init(rawValue:)) ?? .auto
    }
}

/// Global search/cache configuration, edited in Settings → 搜索源.
nonisolated struct SearchSettings: Codable, Hashable, Sendable {
    var defaultProviderRaw: String = SearchProviderID.auto.rawValue
    /// Google Programmable Search Engine (customsearch) — optional.
    var googleAPIKey: String = ""
    var googleCX: String = ""
    /// Unsplash API access key — optional.
    var unsplashAccessKey: String = ""
    /// Pixabay API key — optional (preferred in the auto chain when set).
    var pixabayAPIKey: String = ""
    /// Local image-cache budget in MB (0 = unlimited).
    var cacheMaxMB: Int = 500
    /// Perceptual near-duplicate removal (SimilarityDedup raw value).
    var similarityDedupRaw: String = SimilarityDedup.standard.rawValue
    /// Which judge decides similarity: dHash, Apple Vision AI, or hybrid.
    var imageJudgeRaw: String = ImageJudgeEngine.hybrid.rawValue
    /// Keep running (and updating) after the main window is closed.
    var backgroundUpdateEnabled: Bool = true
    /// Automatic theme-gallery refresh period in minutes (0 = off).
    /// Background refreshes rotate keywords/result-pages to pull fresh,
    /// unseen photos instead of re-fetching page 1 every time.
    var autoRefreshIntervalMinutes: Int = 30
    /// Watch the selected local folder for added/removed photos.
    var watchFolderEnabled: Bool = true

    var imageJudge: ImageJudgeEngine {
        ImageJudgeEngine(rawValue: imageJudgeRaw) ?? .hybrid
    }

    var similarityDedup: SimilarityDedup {
        SimilarityDedup(rawValue: similarityDedupRaw) ?? .standard
    }

    // Backward-compatible decoding: settings saved by older builds lack
    // newer keys and must fall back to defaults instead of failing outright.
    init(
        defaultProviderRaw: String = SearchProviderID.auto.rawValue,
        googleAPIKey: String = "",
        googleCX: String = "",
        unsplashAccessKey: String = "",
        pixabayAPIKey: String = "",
        cacheMaxMB: Int = 500,
        similarityDedupRaw: String = SimilarityDedup.standard.rawValue,
        imageJudgeRaw: String = ImageJudgeEngine.hybrid.rawValue,
        backgroundUpdateEnabled: Bool = true,
        autoRefreshIntervalMinutes: Int = 30,
        watchFolderEnabled: Bool = true
    ) {
        self.defaultProviderRaw = defaultProviderRaw
        self.googleAPIKey = googleAPIKey
        self.googleCX = googleCX
        self.unsplashAccessKey = unsplashAccessKey
        self.pixabayAPIKey = pixabayAPIKey
        self.cacheMaxMB = cacheMaxMB
        self.similarityDedupRaw = similarityDedupRaw
        self.imageJudgeRaw = imageJudgeRaw
        self.backgroundUpdateEnabled = backgroundUpdateEnabled
        self.autoRefreshIntervalMinutes = autoRefreshIntervalMinutes
        self.watchFolderEnabled = watchFolderEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case defaultProviderRaw, googleAPIKey, googleCX, unsplashAccessKey, pixabayAPIKey, cacheMaxMB, similarityDedupRaw, imageJudgeRaw, backgroundUpdateEnabled, autoRefreshIntervalMinutes, autoRefreshIntervalHours, watchFolderEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultProviderRaw = try c.decodeIfPresent(String.self, forKey: .defaultProviderRaw) ?? SearchProviderID.auto.rawValue
        googleAPIKey = try c.decodeIfPresent(String.self, forKey: .googleAPIKey) ?? ""
        googleCX = try c.decodeIfPresent(String.self, forKey: .googleCX) ?? ""
        unsplashAccessKey = try c.decodeIfPresent(String.self, forKey: .unsplashAccessKey) ?? ""
        pixabayAPIKey = try c.decodeIfPresent(String.self, forKey: .pixabayAPIKey) ?? ""
        cacheMaxMB = try c.decodeIfPresent(Int.self, forKey: .cacheMaxMB) ?? 500
        similarityDedupRaw = try c.decodeIfPresent(String.self, forKey: .similarityDedupRaw) ?? SimilarityDedup.standard.rawValue
        imageJudgeRaw = try c.decodeIfPresent(String.self, forKey: .imageJudgeRaw) ?? ImageJudgeEngine.hybrid.rawValue
        backgroundUpdateEnabled = try c.decodeIfPresent(Bool.self, forKey: .backgroundUpdateEnabled) ?? true
if let minutes = try c.decodeIfPresent(Int.self, forKey: .autoRefreshIntervalMinutes) {
            autoRefreshIntervalMinutes = minutes
        } else if let legacyHours = try c.decodeIfPresent(Int.self, forKey: .autoRefreshIntervalHours) {
            autoRefreshIntervalMinutes = legacyHours * 60
        } else {
            autoRefreshIntervalMinutes = 30
        }
        watchFolderEnabled = try c.decodeIfPresent(Bool.self, forKey: .watchFolderEnabled) ?? true
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(defaultProviderRaw, forKey: .defaultProviderRaw)
        try c.encode(googleAPIKey, forKey: .googleAPIKey)
        try c.encode(googleCX, forKey: .googleCX)
        try c.encode(unsplashAccessKey, forKey: .unsplashAccessKey)
        try c.encode(pixabayAPIKey, forKey: .pixabayAPIKey)
        try c.encode(cacheMaxMB, forKey: .cacheMaxMB)
        try c.encode(similarityDedupRaw, forKey: .similarityDedupRaw)
        try c.encode(imageJudgeRaw, forKey: .imageJudgeRaw)
        try c.encode(backgroundUpdateEnabled, forKey: .backgroundUpdateEnabled)
        try c.encode(autoRefreshIntervalMinutes, forKey: .autoRefreshIntervalMinutes)
        try c.encode(watchFolderEnabled, forKey: .watchFolderEnabled)
    }

    var defaultProviderID: SearchProviderID {
        SearchProviderID(rawValue: defaultProviderRaw) ?? .auto
    }
}

nonisolated enum SearchProviderID: String, CaseIterable, Identifiable, Sendable {
    case auto
    case openverse
    case wikimedia
    case picsum
    case google
    case unsplash
    case pixabay

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "自动（推荐，免密钥）"
        case .openverse: return "Openverse"
        case .wikimedia: return "Wikimedia Commons"
        case .picsum: return "Picsum（兜底随机图库）"
        case .google: return "Google 图片搜索"
        case .unsplash: return "Unsplash"
        case .pixabay: return "Pixabay"
        }
    }

    /// Providers needing a user-supplied API key (configured in Settings).
    var requiresKeyInSettings: Bool {
        self == .google || self == .unsplash || self == .pixabay
    }
}

/// One result from a web search, before it is downloaded into the cache.
nonisolated struct RemotePhoto: Identifiable, Hashable, Sendable {
    var remoteURL: URL
    var title: String
    var credit: String?
    var sourcePageURL: URL?
    var providerID: String

    var id: String { remoteURL.absoluteString }
}

nonisolated enum ThemePresets {
    /// Preset themes; keywords are English because web photo search works
    /// best in English — all of them are editable in Settings → 主题.
    static let all: [PhotoTheme] = [
        PhotoTheme(id: "nature", name: "自然风光", keywordsText: "nature landscape, mountains lake scenic", imageCount: 24),
        PhotoTheme(id: "ocean", name: "海洋日落", keywordsText: "ocean sunset, sea beach waves", imageCount: 24),
        PhotoTheme(id: "city", name: "城市夜景", keywordsText: "city skyline night, urban street lights", imageCount: 24),
        PhotoTheme(id: "flowers", name: "四季花草", keywordsText: "flowers spring blossom, garden macro", imageCount: 18),
        PhotoTheme(id: "animals", name: "萌宠", keywordsText: "cute cat, dog puppy portrait", imageCount: 18),
        PhotoTheme(id: "food", name: "美食", keywordsText: "food photography delicious, coffee dessert", imageCount: 18),
        PhotoTheme(id: "architecture", name: "建筑", keywordsText: "architecture building, minimal interior", imageCount: 18),
        PhotoTheme(id: "stars", name: "星空", keywordsText: "starry night sky milky way, astrophotography", imageCount: 18),
        PhotoTheme(id: "china", name: "中国风", keywordsText: "china temple traditional, chinese architecture", imageCount: 18),
    ]
}
