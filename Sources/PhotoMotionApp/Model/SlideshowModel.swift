import AppKit
import Foundation

/// Shared slideshow state, driving the main window and (optionally) the
/// desktop-level dynamic-wallpaper windows from one timer.
@MainActor
final class SlideshowModel: ObservableObject {
    @Published private(set) var photos: [PhotoItem] = []
    @Published private(set) var currentIndex: Int = 0
    @Published var isPlaying: Bool = true {
        didSet { defaults.set(isPlaying, forKey: Keys.isPlaying) }
    }
    @Published var intervalSeconds: Double = 5 {
        didSet { defaults.set(intervalSeconds, forKey: Keys.interval) }
    }
    @Published var effect: KenBurnsEffect = .auto {
        didSet { defaults.set(effect.rawValue, forKey: Keys.effect) }
    }
    @Published var shuffle: Bool = false {
        didSet { defaults.set(shuffle, forKey: Keys.shuffle) }
    }
    /// true = aspect-fill (crop to cover), false = fit whole photo.
    @Published var fillScreen: Bool = true {
        didSet { defaults.set(fillScreen, forKey: Keys.fill) }
    }
    @Published var mode: DisplayMode = .window {
        didSet { defaults.set(mode.rawValue, forKey: Keys.mode) }
    }
    @Published var includeSubfolders: Bool = true {
        didSet {
            defaults.set(includeSubfolders, forKey: Keys.subfolders)
            if let folderURL { loadFolder(folderURL, keepIndex: false) }
        }
    }
    @Published private(set) var folderURL: URL?
    @Published var statusMessage: String = ""
    @Published var isFloating: Bool = false {
        didSet { applyFloating() }
    }

    // MARK: - Themes & web search

    @Published var themes: [PhotoTheme] = ThemePresets.all {
        didSet { persistThemes() }
    }
    @Published var selectedThemeID: String? {
        didSet {
            if let selectedThemeID { defaults.set(selectedThemeID, forKey: Keys.selectedThemeID) }
        }
    }
    @Published var searchSettings: SearchSettings = SearchSettings() {
        didSet { persistSearchSettings() }
    }
    @Published private(set) var isSearching: Bool = false
    /// Pure-image display: only the photo, no chrome (session-only).
    @Published var isPureImageMode: Bool = false
    @Published private(set) var cachePhotoCount: Int = ImageCacheStore.shared.count
    @Published private(set) var cacheByteCount: Int = ImageCacheStore.shared.totalBytes

    private let defaults: UserDefaults
    private var timerTask: Task<Void, Never>?

    var current: PhotoItem? {
        photos.indices.contains(currentIndex) ? photos[currentIndex] : nil
    }

    var isEmpty: Bool { photos.isEmpty }

    private enum Keys {
        static let interval = "intervalSeconds"
        static let isPlaying = "isPlaying"
        static let effect = "effect"
        static let shuffle = "shuffle"
        static let fill = "fillScreen"
        static let mode = "mode"
        static let subfolders = "includeSubfolders"
        static let folderPath = "folderPath"
        static let usedDemo = "usedDemo"
        static let themes = "themes.v1"
        static let selectedThemeID = "selectedThemeID"
        static let searchSettings = "searchSettings.v1"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        intervalSeconds = defaults.object(forKey: Keys.interval) as? Double ?? 5
        isPlaying = defaults.object(forKey: Keys.isPlaying) as? Bool ?? true
        if let raw = defaults.string(forKey: Keys.effect), let e = KenBurnsEffect(rawValue: raw) {
            effect = e
        }
        shuffle = defaults.bool(forKey: Keys.shuffle)
        fillScreen = defaults.object(forKey: Keys.fill) as? Bool ?? true
        if let raw = defaults.string(forKey: Keys.mode), let m = DisplayMode(rawValue: raw) {
            mode = m
        }
        includeSubfolders = defaults.object(forKey: Keys.subfolders) as? Bool ?? true

        // Restore the last folder (non-sandboxed build: plain path is enough).
        if let path = defaults.string(forKey: Keys.folderPath) {
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: path) {
                folderURL = url
                photos = FolderScanner.scan(url, recursive: includeSubfolders).map(PhotoItem.file)
            }
        }
        if let data = defaults.data(forKey: Keys.themes),
           let saved = try? JSONDecoder().decode([PhotoTheme].self, from: data), !saved.isEmpty {
            themes = saved
        }
        if let data = defaults.data(forKey: Keys.searchSettings),
           let saved = try? JSONDecoder().decode(SearchSettings.self, from: data) {
            searchSettings = saved
        }
        selectedThemeID = defaults.string(forKey: Keys.selectedThemeID)
        if photos.isEmpty, defaults.bool(forKey: Keys.usedDemo) {
            photos = DemoPhotos.makeDemoPhotos()
        }
        // Restore the last theme straight from the local cache (works offline).
        if photos.isEmpty, let themeID = selectedThemeID,
           let theme = themes.first(where: { $0.id == themeID }) {
            let cached = ThemeService.cachedItems(for: theme)
            if !cached.isEmpty {
                photos = cached
                statusMessage = "「\(theme.name)」本地缓存已恢复 · \(cached.count) 张（点主题可联网更新）"
            }
        }
        startTimer()
        scheduleSimilarityDedup()
    }

    deinit { timerTask?.cancel() }

    // MARK: - Playlist

    func loadFolder(_ url: URL, keepIndex: Bool = false) {
        selectedThemeID = nil
        folderURL = url
        defaults.set(url.path, forKey: Keys.folderPath)
        defaults.set(false, forKey: Keys.usedDemo)
        photos = FolderScanner.scan(url, recursive: includeSubfolders).map(PhotoItem.file)
        if !keepIndex { currentIndex = 0 }
        currentIndex = photos.isEmpty ? 0 : min(currentIndex, photos.count - 1)
        statusMessage = photos.isEmpty
            ? "文件夹里没有找到照片（\(url.lastPathComponent)）"
            : "已载入 \(photos.count) 张照片 · \(url.lastPathComponent)"
        scheduleSimilarityDedup()
    }

    func addURLs(_ urls: [URL]) {
        let found = FolderScanner.expand(urls, recursive: includeSubfolders)
        guard !found.isEmpty else {
            statusMessage = "没有找到可显示的图片"
            return
        }
        // First folder-like URL becomes the remembered folder (if exactly one dir and no files).
        if urls.count == 1, urls[0].hasDirectoryPath || isDirectory(urls[0]) {
            loadFolder(urls[0])
            return
        }
        var seen = Set(photos.compactMap { $0.url.map(FolderScanner.dedupKey) })
        let additions = found.filter { seen.insert(FolderScanner.dedupKey($0)).inserted }.map(PhotoItem.file)
        photos.append(contentsOf: additions)
        statusMessage = "新增 \(additions.count) 张，共 \(photos.count) 张"
        scheduleSimilarityDedup()
    }

    func useDemoPhotos() {
        selectedThemeID = nil
        photos = DemoPhotos.makeDemoPhotos()
        currentIndex = 0
        folderURL = nil
        defaults.set(true, forKey: Keys.usedDemo)
        defaults.removeObject(forKey: Keys.folderPath)
        statusMessage = "演示照片已载入（想看自己的照片，把文件夹拖进来即可）"
    }

    func removeCurrent() {
        guard photos.indices.contains(currentIndex) else { return }
        let removed = photos.remove(at: currentIndex)
        if let url = removed.url { PhotoLoader.shared.invalidate(url: url) }
        if currentIndex >= photos.count { currentIndex = max(photos.count - 1, 0) }
        statusMessage = photos.isEmpty ? "播放列表已清空" : "已删除 \(removed.title)"
    }

    func clearAll() {
        photos = []
        currentIndex = 0
        folderURL = nil
        defaults.removeObject(forKey: Keys.folderPath)
        defaults.set(false, forKey: Keys.usedDemo)
        statusMessage = "已清空，拖入照片文件夹开始"
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
    }

    // MARK: - Playback

    func togglePlaying() { isPlaying.toggle() }

    func goNext() { advance() }

    func goPrevious() {
        guard !photos.isEmpty else { return }
        currentIndex = (currentIndex - 1 + photos.count) % photos.count
    }

    func goTo(index: Int) {
        guard photos.indices.contains(index) else { return }
        currentIndex = index
    }

    func advance() {
        guard !photos.isEmpty else { return }
        if photos.count == 1 { currentIndex = 0; return }
        if shuffle {
            var next = currentIndex
            while next == currentIndex {
                next = Int.random(in: 0..<photos.count)
            }
            currentIndex = next
        } else {
            currentIndex = (currentIndex + 1) % photos.count
        }
    }

    /// Motion for the current photo (deterministic per playlist position).
    func motionSpec() -> MotionSpec {
        MotionSpec.spec(for: effect, seed: currentIndex)
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let wait = max(self?.intervalSeconds ?? 5, 1)
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard let self, self.isPlaying, !self.photos.isEmpty else { continue }
                self.advance()
            }
        }
    }

    // MARK: - Theme web search

    var currentTheme: PhotoTheme? {
        themes.first { $0.id == selectedThemeID }
    }

    func applyTheme(_ theme: PhotoTheme) async {
        selectedThemeID = theme.id
        await loadThemePhotos(theme)
    }

    /// Free-form keyword search (the search box in the main window).
    func searchKeyword(_ keyword: String) async {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSearching else { return }
        let adhoc = PhotoTheme(
            id: "search-\(trimmed)",
            name: trimmed,
            keywordsText: trimmed,
            imageCount: 24,
            providerRaw: searchSettings.defaultProviderRaw
        )
        selectedThemeID = nil
        await loadThemePhotos(adhoc)
    }

    func refreshCurrentTheme() async {
        guard let theme = currentTheme else { return }
        await loadThemePhotos(theme)
    }

    func clearFingerprintDatabase() {
        FingerprintStore.shared.clearAll()
        statusMessage = "指纹数据库已清空（下次分辨相似图片时会重新计算并存回）"
    }

    func clearImageCache() {
        ImageCacheStore.shared.clearAll()
        refreshCacheStats()
        statusMessage = "本地图片缓存已清空"
    }

    func refreshCacheStats() {
        cachePhotoCount = ImageCacheStore.shared.count
        cacheByteCount = ImageCacheStore.shared.totalBytes
    }

    private func loadThemePhotos(_ theme: PhotoTheme) async {
        guard !isSearching else { return }
        isSearching = true
        defer { isSearching = false }

        // Cache first: show whatever we already have instantly, then refresh online.
        let cached = ThemeService.cachedItems(for: theme)
        if !cached.isEmpty {
            photos = cached
            currentIndex = 0
            folderURL = nil
            statusMessage = "「\(theme.name)」本地缓存 \(cached.count) 张，正在网上更新…"
        } else {
            statusMessage = "正在网上搜索「\(theme.name)」…"
        }

        do {
            let result = try await ThemeService.fetch(theme: theme, settings: searchSettings) { [weak self] message in
                Task { @MainActor [weak self] in self?.statusMessage = message }
            }
            photos = result.items
            currentIndex = 0
            folderURL = nil
            defaults.set(false, forKey: Keys.usedDemo)
            refreshCacheStats()
            statusMessage = "「\(theme.name)」共 \(result.items.count) 张 · 本地缓存命中 \(result.cachedCount) · 新下载 \(result.downloadedCount)"
                + (result.similarRemovedCount > 0 ? " · 已去除 \(result.similarRemovedCount) 张过于相似的图片" : "")
        } catch {
            refreshCacheStats()
            if cached.isEmpty {
                statusMessage = "搜索失败：\(error.localizedDescription)"
            } else {
                statusMessage = "联网更新失败（\(error.localizedDescription)），继续显示本地缓存 \(cached.count) 张"
            }
        }
    }

    // MARK: - Theme management (Settings window)

    func addTheme() {
        let theme = PhotoTheme(name: "新主题", keywordsText: "nature", imageCount: 18)
        themes.append(theme)
        selectedThemeID = theme.id
        statusMessage = "已新建主题「新主题」，在设置里把关键词改成你想要的"
    }

    func removeTheme(id: String) {
        themes.removeAll { $0.id == id }
        if selectedThemeID == id { selectedThemeID = nil }
        if themes.isEmpty { themes = ThemePresets.all }
    }

    func updateThemeCount(id: String, count: Int) {
        if let index = themes.firstIndex(where: { $0.id == id }) {
            themes[index].imageCount = min(max(count, 1), 60)
        }
    }

    func restorePresetThemes() {
        themes = ThemePresets.all
        statusMessage = "已恢复 \(ThemePresets.all.count) 个预置主题"
    }

    func pruneImageCache() {
        let maxBytes = searchSettings.cacheMaxMB > 0 ? searchSettings.cacheMaxMB * 1024 * 1024 : 0
        ImageCacheStore.shared.prune(maxBytes: maxBytes)
        refreshCacheStats()
        statusMessage = "已按上限清理旧缓存 · 现占 \(SettingsView.byteText(cacheByteCount)) / \(cachePhotoCount) 张"
    }

    /// Toggle near-duplicate removal from the control bar / menu.
    func toggleSimilarityDedup() {
        if searchSettings.similarityDedup == .off {
            searchSettings.similarityDedupRaw = SimilarityDedup.standard.rawValue
            statusMessage = "已开启相似图片分辨（标准）"
            scheduleSimilarityDedup()
        } else {
            searchSettings.similarityDedupRaw = SimilarityDedup.off.rawValue
            statusMessage = "已关闭相似图片分辨，播放列表不再自动删图"
        }
    }

    /// Asynchronously distinguish overly similar photos in the current
    /// playlist and drop the extras (keeping the best-quality copy).
    /// No-ops when the playlist changed while hashing was in flight.
    private func scheduleSimilarityDedup() {
        let dedup = searchSettings.similarityDedup
        guard dedup != .off, photos.count > 1 else { return }
        let snapshot = photos
        let snapshotIDs = snapshot.map(\.id)
        let engine = searchSettings.imageJudge
        let dhashThreshold = dedup.threshold
        let visionThreshold = dedup.visionThreshold
        Task.detached(priority: .utility) { [weak self] in
            let filtered = PerceptualDedup.deduplicate(
                snapshot,
                engine: engine,
                dhashThreshold: dhashThreshold,
                visionThreshold: visionThreshold
            )
            guard filtered.removedCount > 0 else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.photos.map(\.id) == snapshotIDs else { return }
                let currentID = self.current?.id
                self.photos = filtered.kept
                if let currentID, let idx = filtered.kept.firstIndex(where: { $0.id == currentID }) {
                    self.currentIndex = idx
                } else {
                    self.currentIndex = min(self.currentIndex, max(filtered.kept.count - 1, 0))
                }
                self.statusMessage = "已分辨相似图片：去掉 \(filtered.removedCount) 张过于相似的，保留 \(filtered.kept.count) 张"
            }
        }
    }

    private func persistThemes() {
        if let data = try? JSONEncoder().encode(themes) {
            defaults.set(data, forKey: Keys.themes)
        }
    }

    private func persistSearchSettings() {
        if let data = try? JSONEncoder().encode(searchSettings) {
            defaults.set(data, forKey: Keys.searchSettings)
        }
    }

    private func applyFloating() {
        guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.title != "" }) else { return }
        window.level = isFloating ? .floating : .normal
    }
}
