import Foundation

nonisolated enum SearchError: LocalizedError {
    case missingConfiguration(String)
    case noResults(provider: String, keyword: String)
    case httpStatus(Int, provider: String)
    case invalidImageData
    case decoding(provider: String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .missingConfiguration(let message): return message
        case .noResults(let provider, let keyword): return "\(provider) 没有找到「\(keyword)」的图片"
        case .httpStatus(let code, let provider): return "\(provider) 返回 HTTP \(code)"
        case .invalidImageData: return "下载的内容不是有效图片"
        case .decoding(let provider): return "无法解析 \(provider) 的搜索结果"
        case .network(let message): return "网络请求失败：\(message)"
        }
    }
}

/// Pure URL builders + response parsers, split out so they are unit-testable
/// without any network access.
nonisolated enum ProviderURLs {
    static func openverse(keyword: String, count: Int, page: Int = 1) -> URL {
        var components = URLComponents(string: "https://api.openverse.org/v1/images/")!
        var items = [
            URLQueryItem(name: "q", value: keyword),
            URLQueryItem(name: "page_size", value: String(max(count, 1))),
            URLQueryItem(name: "license_type", value: "all"),
        ]
        if page > 1 { items.append(URLQueryItem(name: "page", value: String(page))) }
        components.queryItems = items
        return components.url!
    }

    static func wikimedia(keyword: String, count: Int, offset: Int = 0) -> URL {
        var components = URLComponents(string: "https://commons.wikimedia.org/w/api.php")!
        var items = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrsearch", value: "\(keyword) filetype:bitmap"),
            URLQueryItem(name: "gsrnamespace", value: "6"),
            URLQueryItem(name: "gsrlimit", value: String(max(count, 1))),
            URLQueryItem(name: "prop", value: "imageinfo"),
            URLQueryItem(name: "iiprop", value: "url"),
            URLQueryItem(name: "iiurlwidth", value: "1600"),
        ]
        if offset > 0 { items.append(URLQueryItem(name: "gsroffset", value: String(offset))) }
        components.queryItems = items
        return components.url!
    }

    static func picsum(seed: String, width: Int = 1600, height: Int = 1000) -> URL {
        // Picsum seed URLs: deterministic photo per seed (redirects to the
        // actual image; URLSession follows it when downloading).
        let slug = seed.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let safeSeed = slug.isEmpty ? "photomotion" : slug
        return URL(string: "https://picsum.photos/seed/\(safeSeed)/\(width)/\(height)")!
    }

    static func google(keyword: String, count: Int, apiKey: String, cx: String) -> URL {
        var components = URLComponents(string: "https://www.googleapis.com/customsearch/v1")!
        components.queryItems = [
            URLQueryItem(name: "q", value: keyword),
            URLQueryItem(name: "searchType", value: "image"),
            URLQueryItem(name: "num", value: String(min(max(count, 1), 10))),
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "cx", value: cx),
        ]
        return components.url!
    }

    static func unsplash(keyword: String, count: Int, accessKey: String, page: Int = 1) -> URL {
        var components = URLComponents(string: "https://api.unsplash.com/search/photos")!
        var items = [
            URLQueryItem(name: "query", value: keyword),
            URLQueryItem(name: "per_page", value: String(min(max(count, 1), 30))),
            URLQueryItem(name: "orientation", value: "landscape"),
            URLQueryItem(name: "client_id", value: accessKey),
        ]
        if page > 1 { items.append(URLQueryItem(name: "page", value: String(page))) }
        components.queryItems = items
        return components.url!
    }

    static func pixabay(keyword: String, count: Int, apiKey: String, page: Int = 1) -> URL {
        var components = URLComponents(string: "https://pixabay.com/api/")!
        var items = [
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "q", value: keyword),
            URLQueryItem(name: "image_type", value: "photo"),
            URLQueryItem(name: "orientation", value: "landscape"),
            URLQueryItem(name: "min_width", value: "1280"),
            URLQueryItem(name: "safesearch", value: "true"),
            URLQueryItem(name: "per_page", value: String(min(max(count, 3), 200))),
        ]
        if page > 1 { items.append(URLQueryItem(name: "page", value: String(page))) }
        components.queryItems = items
        return components.url!
    }
}

/// Parsers for each provider's JSON shape (fixture-tested, no network).
nonisolated enum ProviderParsers {
    private struct OpenverseResponse: Decodable {
        struct Item: Decodable {
            var title: String?
            var url: String?
            var foreign_landing_url: String?
            var creator: String?
        }
        var results: [Item]?
    }

    static func parseOpenverse(_ data: Data) throws -> [RemotePhoto] {
        let response: OpenverseResponse
        do { response = try JSONDecoder().decode(OpenverseResponse.self, from: data) }
        catch { throw SearchError.decoding(provider: "Openverse") }
        return (response.results ?? []).compactMap { item in
            guard let urlString = item.url, let url = URL(string: urlString) else { return nil }
            return RemotePhoto(
                remoteURL: url,
                title: cleanTitle(item.title),
                credit: item.creator,
                sourcePageURL: item.foreign_landing_url.flatMap(URL.init(string:)),
                providerID: "openverse"
            )
        }
    }

    private struct WikimediaResponse: Decodable {
        struct Query: Decodable {
            struct Page: Decodable {
                var title: String?
                var imageinfo: [Info]?
                struct Info: Decodable {
                    var url: String?
                    var thumburl: String?
                    var descriptionurl: String?
                }
            }
            var pages: [String: Page]?
        }
        var query: Query?
    }

    static func parseWikimedia(_ data: Data) throws -> [RemotePhoto] {
        let response: WikimediaResponse
        do { response = try JSONDecoder().decode(WikimediaResponse.self, from: data) }
        catch { throw SearchError.decoding(provider: "Wikimedia Commons") }
        let pages = (response.query?.pages ?? [:]).values.sorted { ($0.title ?? "") < ($1.title ?? "") }
        return pages.compactMap { page in
            guard let info = page.imageinfo?.first,
                  let urlString = info.thumburl ?? info.url,
                  let url = URL(string: urlString) else { return nil }
            return RemotePhoto(
                remoteURL: url,
                title: cleanTitle(page.title),
                credit: "Wikimedia Commons",
                sourcePageURL: info.descriptionurl.flatMap(URL.init(string:)),
                providerID: "wikimedia"
            )
        }
    }

    private struct GoogleResponse: Decodable {
        struct Item: Decodable {
            var title: String?
            var link: String?
        }
        var items: [Item]?
    }

    static func parseGoogle(_ data: Data) throws -> [RemotePhoto] {
        let response: GoogleResponse
        do { response = try JSONDecoder().decode(GoogleResponse.self, from: data) }
        catch { throw SearchError.decoding(provider: "Google") }
        return (response.items ?? []).compactMap { item in
            guard let urlString = item.link, let url = URL(string: urlString) else { return nil }
            return RemotePhoto(
                remoteURL: url,
                title: cleanTitle(item.title),
                credit: "Google 图片搜索",
                sourcePageURL: nil,
                providerID: "google"
            )
        }
    }

    private struct UnsplashResponse: Decodable {
        struct Item: Decodable {
            var alt_description: String?
            var description: String?
            var urls: Urls?
            var user: User?
            var links: Links?
            struct Urls: Decodable { var raw: String?; var regular: String? }
            struct User: Decodable { var name: String? }
            struct Links: Decodable { var html: String? }
        }
        var results: [Item]?
    }

    static func parseUnsplash(_ data: Data) throws -> [RemotePhoto] {
        let response: UnsplashResponse
        do { response = try JSONDecoder().decode(UnsplashResponse.self, from: data) }
        catch { throw SearchError.decoding(provider: "Unsplash") }
        return (response.results ?? []).compactMap { item in
            guard let urlString = item.urls?.regular ?? item.urls?.raw,
                  let url = URL(string: urlString) else { return nil }
            return RemotePhoto(
                remoteURL: url,
                title: cleanTitle(item.alt_description ?? item.description),
                credit: item.user?.name.map { "Unsplash · \($0)" } ?? "Unsplash",
                sourcePageURL: item.links?.html.flatMap(URL.init(string:)),
                providerID: "unsplash"
            )
        }
    }

    private struct PixabayResponse: Decodable {
        struct Hit: Decodable {
            var tags: String?
            var webformatURL: String?
            var largeImageURL: String?
            var fullHDURL: String?
            var pageURL: String?
            var user: String?
        }
        var hits: [Hit]?
    }

    static func parsePixabay(_ data: Data) throws -> [RemotePhoto] {
        let response: PixabayResponse
        do { response = try JSONDecoder().decode(PixabayResponse.self, from: data) }
        catch { throw SearchError.decoding(provider: "Pixabay") }
        return (response.hits ?? []).compactMap { hit in
            guard let urlString = hit.fullHDURL ?? hit.largeImageURL ?? hit.webformatURL,
                  let url = URL(string: urlString) else { return nil }
            return RemotePhoto(
                remoteURL: url,
                title: cleanTitle(hit.tags),
                credit: hit.user.map { "Pixabay \u{00B7} \($0)" } ?? "Pixabay",
                sourcePageURL: hit.pageURL.flatMap(URL.init(string:)),
                providerID: "pixabay"
            )
        }
    }

    static func cleanTitle(_ title: String?) -> String {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "网上图片" : trimmed
    }
}

protocol PhotoSearchProvider: Sendable {
    var providerID: SearchProviderID { get }
    func search(keyword: String, keywords: [String], count: Int) async throws -> [RemotePhoto]
}

private func httpGet(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
    var request = URLRequest(url: url)
    request.timeoutInterval = 20
    request.setValue("PhotoMotion/1.0 (macOS; local photo wallpaper app)", forHTTPHeaderField: "User-Agent")
    for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
    do {
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SearchError.httpStatus(http.statusCode, provider: url.host ?? "网络")
        }
        return data
    } catch let error as SearchError {
        throw error
    } catch {
        throw SearchError.network(error.localizedDescription)
    }
}

nonisolated struct OpenverseProvider: PhotoSearchProvider {
    var variant: Int = 0
    var providerID: SearchProviderID { .openverse }
    func search(keyword: String, keywords: [String], count: Int) async throws -> [RemotePhoto] {
        // Variety refreshes (variant > 0) walk deeper result pages instead
        // of always returning the same top hits.
        let page = variant > 0 ? (variant % 50) + 1 : 1
        let data = try await httpGet(ProviderURLs.openverse(keyword: keyword, count: count, page: page))
        let results = try ProviderParsers.parseOpenverse(data)
        if results.isEmpty { throw SearchError.noResults(provider: "Openverse", keyword: keyword) }
        return results
    }
}

nonisolated struct WikimediaProvider: PhotoSearchProvider {
    var variant: Int = 0
    var providerID: SearchProviderID { .wikimedia }
    func search(keyword: String, keywords: [String], count: Int) async throws -> [RemotePhoto] {
        let offset = variant > 0 ? (variant % 20) * 50 : 0
        let data = try await httpGet(ProviderURLs.wikimedia(keyword: keyword, count: count, offset: offset))
        let results = try ProviderParsers.parseWikimedia(data)
        if results.isEmpty { throw SearchError.noResults(provider: "Wikimedia Commons", keyword: keyword) }
        return results
    }
}

/// Picsum needs no search call at all — the seeded URL itself is the photo.
/// It is a curated general photo library (not keyword search), so it only
/// serves as the last-resort fallback in the auto chain and is labelled as
/// such in the credit line.
nonisolated struct PicsumProvider: PhotoSearchProvider {
    var variant: Int = 0
    var providerID: SearchProviderID { .picsum }
    func search(keyword: String, keywords: [String], count: Int) async throws -> [RemotePhoto] {
        // Variety refreshes use a per-round unique seed, so every round
        // downloads genuinely different photos instead of the same set.
        let stamp = Int(Date().timeIntervalSince1970)
        return (0..<max(count, 1)).map { index in
            let seed = variant > 0 ? "\(keyword)-v\(variant)-\(index)-\(stamp)" : "\(keyword)-\(index)"
            return RemotePhoto(
                remoteURL: ProviderURLs.picsum(seed: seed),
                title: "\(keyword) · Picsum 随机图库",
                credit: "Picsum",
                sourcePageURL: nil,
                providerID: "picsum"
            )
        }
    }
}

nonisolated struct GoogleProvider: PhotoSearchProvider {
    var settings: SearchSettings
    var variant: Int = 0
    var providerID: SearchProviderID { .google }
    func search(keyword: String, keywords: [String], count: Int) async throws -> [RemotePhoto] {
        guard !settings.googleAPIKey.isEmpty, !settings.googleCX.isEmpty else {
            throw SearchError.missingConfiguration("Google 搜索需要在「设置 > 搜索源」里填入 API Key 和搜索引擎 ID (cx)")
        }
        // Google Custom Search returns at most 10 images per request.
        var collected: [RemotePhoto] = []
        // Variety refreshes rotate the result window (1, 11, 21, ... 81)
        // so each round pulls a different slice, not the same top hits.
        var start = variant > 0 ? 1 + (variant % 9) * 10 : 1
        while collected.count < count && start <= 91 {
            var url = ProviderURLs.google(keyword: keyword, count: min(10, count - collected.count), apiKey: settings.googleAPIKey, cx: settings.googleCX)
            if start > 1 {
                var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
                components.queryItems?.append(URLQueryItem(name: "start", value: String(start)))
                url = components.url!
            }
            let data = try await httpGet(url)
            let page = try ProviderParsers.parseGoogle(data)
            if page.isEmpty { break }
            collected.append(contentsOf: page)
            start += page.count
        }
        if collected.isEmpty { throw SearchError.noResults(provider: "Google", keyword: keyword) }
        return collected
    }
}

nonisolated struct UnsplashProvider: PhotoSearchProvider {
    var settings: SearchSettings
    var variant: Int = 0
    var providerID: SearchProviderID { .unsplash }
    func search(keyword: String, keywords: [String], count: Int) async throws -> [RemotePhoto] {
        guard !settings.unsplashAccessKey.isEmpty else {
            throw SearchError.missingConfiguration("Unsplash 需要在「设置 > 搜索源」里填入 Access Key")
        }
        let data = try await httpGet(
            ProviderURLs.unsplash(keyword: keyword, count: count, accessKey: settings.unsplashAccessKey, page: variant + 1)
        )
        let results = try ProviderParsers.parseUnsplash(data)
        if results.isEmpty { throw SearchError.noResults(provider: "Unsplash", keyword: keyword) }
        return results
    }
}

nonisolated struct PixabayProvider: PhotoSearchProvider {
    var settings: SearchSettings
    var variant: Int = 0
    var providerID: SearchProviderID { .pixabay }
    func search(keyword: String, keywords: [String], count: Int) async throws -> [RemotePhoto] {
        guard !settings.pixabayAPIKey.isEmpty else {
            throw SearchError.missingConfiguration("Pixabay 需要在「设置 > 搜索源」里填入 API Key（pixabay.com 免费注册即可获得）")
        }
        // Pixabay caps accessible results at page*per_page <= 500, so rotate
        // through the first 10 pages across variety refreshes.
        let page = variant > 0 ? (variant % 10) + 1 : 1
        let data = try await httpGet(
            ProviderURLs.pixabay(keyword: keyword, count: count, apiKey: settings.pixabayAPIKey, page: page)
        )
        let results = try ProviderParsers.parsePixabay(data)
        if results.isEmpty { throw SearchError.noResults(provider: "Pixabay", keyword: keyword) }
        return results
    }
}

nonisolated enum PhotoSearchFactory {
    static func provider(for id: SearchProviderID, settings: SearchSettings, variant: Int = 0) -> any PhotoSearchProvider {
        switch id {
        case .auto, .openverse: return OpenverseProvider(variant: variant)
        case .wikimedia: return WikimediaProvider(variant: variant)
        case .picsum: return PicsumProvider(variant: variant)
        case .google: return GoogleProvider(settings: settings, variant: variant)
        case .unsplash: return UnsplashProvider(settings: settings, variant: variant)
        case .pixabay: return PixabayProvider(settings: settings, variant: variant)
        }
    }

    /// Auto chain: Pixabay first (only when an API key is configured; it
    /// throws instantly otherwise), then free no-key providers. First
    /// non-empty result wins.
    static let autoChain: [SearchProviderID] = [.pixabay, .openverse, .wikimedia, .picsum]
}
