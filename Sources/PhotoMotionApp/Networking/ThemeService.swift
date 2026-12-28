import Foundation

struct ThemeFetchResult: Sendable {
    var items: [PhotoItem]
    var cachedCount: Int
    var downloadedCount: Int
    var searchedCount: Int
    /// Photos dropped because a perceptually near-identical photo was kept.
    var similarRemovedCount: Int = 0
}

/// Theme → web search → download into the local cache → playlist items.
/// Cache hits never touch the network for the image itself, so a previously
/// fetched theme keeps working fully offline.
nonisolated enum ThemeService {
    static func cachedItems(for theme: PhotoTheme, cache: ImageCacheStore = .shared) -> [PhotoItem] {
        cache.entries(for: theme).compactMap { entry in
            guard let file = cache.cachedFileURL(for: URL(string: entry.remoteURLString) ?? cache.baseURL.appendingPathComponent(entry.fileName)) else {
                return nil
            }
            return PhotoItem(
                id: "cache-\(entry.key)",
                url: file,
                title: entry.title,
                remoteURL: URL(string: entry.remoteURLString),
                credit: entry.credit,
                sourceName: entry.providerID
            )
        }
    }

    static func fetch(
        theme: PhotoTheme,
        settings: SearchSettings,
        cache: ImageCacheStore = .shared,
        variant: Int = 0,
        progress: @Sendable (String) -> Void = { _ in }
    ) async throws -> ThemeFetchResult {
        let allKeywords = theme.keywords.isEmpty ? [theme.name] : theme.keywords
        // Variety refresh (variant > 0): ONE rotating keyword per round
        // (plus rotated result pages in providers), so every round finds
        // pictures the playlist hasn't seen instead of page 1 again.
        let keywords = variant > 0 ? [allKeywords[variant % allKeywords.count]] : allKeywords

        // 1) Search every keyword, de-duplicated by remote URL.
        var remotes: [RemotePhoto] = []
        var seen = Set<String>()
        var lastError: Error?
        for keyword in keywords {
            progress("正在网上搜索「\(keyword)」…")
            do {
                let found = try await search(keyword: keyword, keywords: keywords, theme: theme, settings: settings, variant: variant)
                for photo in found where seen.insert(photo.remoteURL.absoluteString).inserted {
                    remotes.append(photo)
                }
            } catch {
                lastError = error
            }
        }
        guard !remotes.isEmpty else {
            throw lastError ?? SearchError.noResults(provider: "网络搜索", keyword: keywords.joined(separator: ", "))
        }
        remotes = Array(remotes.prefix(max(theme.imageCount, 1)))

        // 2) Resolve each remote: cache hit (instant, offline-safe) or download.
        progress("找到 \(remotes.count) 张，正在下载到本地缓存…")
        var itemsByIndex: [Int: PhotoItem] = [:]
        var cachedCount = 0
        var downloadedCount = 0

        await withTaskGroup(of: (Int, PhotoItem?, Bool).self) { group in
            for (index, remote) in remotes.enumerated() {
                group.addTask {
                    if let cached = cache.cachedFileURL(for: remote.remoteURL) {
                        return (index, PhotoItem(
                            id: "cache-\(ImageCacheStore.key(for: remote.remoteURL))",
                            url: cached,
                            title: remote.title,
                            remoteURL: remote.remoteURL,
                            credit: remote.credit,
                            sourceName: remote.providerID
                        ), true)
                    }
                    do {
                        let data = try await download(remote.remoteURL)
                        let entry = try cache.store(data: data, remote: remote, theme: theme)
                        return (index, PhotoItem(
                            id: "cache-\(entry.key)",
                            url: cache.baseURL.appendingPathComponent(entry.fileName),
                            title: remote.title,
                            remoteURL: remote.remoteURL,
                            credit: remote.credit,
                            sourceName: remote.providerID
                        ), false)
                    } catch {
                        return (index, nil, false)
                    }
                }
            }
            for await (index, item, wasCached) in group {
                if let item {
                    itemsByIndex[index] = item
                    if wasCached { cachedCount += 1 } else { downloadedCount += 1 }
                }
            }
        }

        let maxBytes = settings.cacheMaxMB > 0 ? settings.cacheMaxMB * 1024 * 1024 : 0
        cache.prune(maxBytes: maxBytes)

        var ordered = itemsByIndex.sorted { $0.key < $1.key }.map(\.value)

        // Distinguish & drop overly similar photos (same shot, re-cropped /
        // resized / re-uploaded variants), keeping the best-quality copy.
        // Files stay in the cache; only the playlist is filtered.
        var similarRemoved = 0
        let dedup = settings.similarityDedup
        if dedup != .off {
            progress("正在分辨相似图片…")
            let filtered = PerceptualDedup.deduplicate(
                ordered,
                engine: settings.imageJudge,
                dhashThreshold: dedup.threshold,
                visionThreshold: dedup.visionThreshold
            )
            ordered = filtered.kept
            similarRemoved = filtered.removedCount
        }

        guard !ordered.isEmpty else {
            throw SearchError.noResults(provider: "图片下载", keyword: keywords.joined(separator: ", "))
        }
        return ThemeFetchResult(
            items: ordered,
            cachedCount: cachedCount,
            downloadedCount: downloadedCount,
            searchedCount: remotes.count,
            similarRemovedCount: similarRemoved
        )
    }

    private static func search(
        keyword: String,
        keywords: [String],
        theme: PhotoTheme,
        settings: SearchSettings,
        variant: Int = 0
    ) async throws -> [RemotePhoto] {
        let count = max(theme.imageCount / max(keywords.count, 1), 1)
        let chosen = theme.providerID == .auto ? settings.defaultProviderID : theme.providerID
        if chosen == .auto {
            var lastError: Error?
            for id in PhotoSearchFactory.autoChain {
                do {
                    return try await PhotoSearchFactory.provider(for: id, settings: settings, variant: variant)
                        .search(keyword: keyword, keywords: keywords, count: count)
                } catch {
                    lastError = error
                }
            }
            throw lastError ?? SearchError.noResults(provider: "自动搜索", keyword: keyword)
        }
        return try await PhotoSearchFactory.provider(for: chosen, settings: settings, variant: variant)
            .search(keyword: keyword, keywords: keywords, count: count)
    }

    private static func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("PhotoMotion/1.0 (macOS; local photo wallpaper app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SearchError.httpStatus(http.statusCode, provider: url.host ?? "图片服务器")
        }
        return data
    }
}
