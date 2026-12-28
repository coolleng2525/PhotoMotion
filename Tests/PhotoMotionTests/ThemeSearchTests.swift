import Foundation
import Testing
@testable import PhotoMotionApp

@MainActor
struct ThemeParsingTests {
    @Test("keywords split on ASCII/Chinese commas and newlines, trimmed")
    func keywordSplitting() {
        let theme = PhotoTheme(name: "海洋", keywordsText: " ocean, sunset，海边、 waves\n ")
        #expect(theme.keywords == ["ocean", "sunset", "海边", "waves"])
    }

    @Test("preset themes have unique ids and non-empty keywords")
    func presetsSane() {
        #expect(Set(ThemePresets.all.map(\.id)).count == ThemePresets.all.count)
        #expect(ThemePresets.all.allSatisfy { !$0.keywords.isEmpty })
    }

    @Test("provider round-trips through settings raw value")
    func providerRaw() {
        var settings = SearchSettings()
        settings.defaultProviderRaw = SearchProviderID.google.rawValue
        #expect(settings.defaultProviderID == .google)
        settings.defaultProviderRaw = "bogus"
        #expect(settings.defaultProviderID == .auto)
    }
}

@MainActor
struct ProviderURLParserTests {
    @Test("Openverse URL carries the query")
    func openverseURL() {
        let url = ProviderURLs.openverse(keyword: "ocean sunset", count: 12)
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        #expect(components?.host == "api.openverse.org")
        #expect(components?.queryItems?.first { $0.name == "q" }?.value == "ocean sunset")
    }

    @Test("Google URL carries searchType=image, key and cx")
    func googleURL() {
        let url = ProviderURLs.google(keyword: "cats", count: 5, apiKey: "K", cx: "CX1")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "searchType" }?.value == "image")
        #expect(items.first { $0.name == "key" }?.value == "K")
        #expect(items.first { $0.name == "cx" }?.value == "CX1")
    }

    @Test("Picsum seed URL is slugified and sized")
    func picsumURL() {
        let url = ProviderURLs.picsum(seed: "Ocean Sunset-2")
        #expect(url.absoluteString == "https://picsum.photos/seed/ocean-sunset-2/1600/1000")
    }

    @Test("variety pages appear only when rotated (Openverse page / Wikimedia offset / Unsplash page)")
    func varietyURLs() {
        let ov = ProviderURLs.openverse(keyword: "cats", count: 12, page: 3)
        let ovItems = URLComponents(url: ov, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(ovItems.first { $0.name == "page" }?.value == "3")
        let ov1 = ProviderURLs.openverse(keyword: "cats", count: 12)
        let ov1Items = URLComponents(url: ov1, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(ov1Items.first { $0.name == "page" } == nil)

        let wm = ProviderURLs.wikimedia(keyword: "cats", count: 20, offset: 100)
        let wmItems = URLComponents(url: wm, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(wmItems.first { $0.name == "gsroffset" }?.value == "100")

        let un = ProviderURLs.unsplash(keyword: "cats", count: 10, accessKey: "K", page: 4)
        let unItems = URLComponents(url: un, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(unItems.first { $0.name == "page" }?.value == "4")
    }

    @Test("Openverse parser extracts url/title/creator, skips bad rows")
    func parseOpenverse() throws {
        let json = """
        {"results":[
          {"title":"Sea at dusk","url":"https://example.com/a.jpg","foreign_landing_url":"https://example.com/a","creator":"Jane"},
          {"title":"broken","url":""}
        ]}
        """
        let photos = try ProviderParsers.parseOpenverse(Data(json.utf8))
        #expect(photos.count == 1)
        #expect(photos.first?.title == "Sea at dusk")
        #expect(photos.first?.credit == "Jane")
        #expect(photos.first?.providerID == "openverse")
    }

    @Test("Wikimedia parser uses thumburl")
    func parseWikimedia() throws {
        let json = """
        {"query":{"pages":{
          "1":{"title":"File:Ocean.jpg","imageinfo":[{"url":"https://upload.example/full.jpg","thumburl":"https://upload.example/thumb.jpg","descriptionurl":"https://commons.example/File:Ocean.jpg"}]}
        }}}
        """
        let photos = try ProviderParsers.parseWikimedia(Data(json.utf8))
        #expect(photos.count == 1)
        #expect(photos.first?.remoteURL.absoluteString == "https://upload.example/thumb.jpg")
    }

    @Test("Google parser extracts image links; empty title falls back")
    func parseGoogle() throws {
        let json = """
        {"items":[
          {"title":"Cat","link":"https://example.com/cat.png"},
          {"title":"","link":"https://example.com/dog.png"}
        ]}
        """
        let photos = try ProviderParsers.parseGoogle(Data(json.utf8))
        #expect(photos.map(\.title) == ["Cat", "网上图片"])
    }

    @Test("Unsplash parser builds credit from user name")
    func parseUnsplash() throws {
        let json = """
        {"results":[{"alt_description":"Night sky","urls":{"regular":"https://images.example/night.jpg"},"user":{"name":"Kai"},"links":{"html":"https://unsplash.example/photos/x"}}]}
        """
        let photos = try ProviderParsers.parseUnsplash(Data(json.utf8))
        #expect(photos.first?.credit == "Unsplash · Kai")
    }

    @Test("Google provider without keys in settings throws a configuration error")
    func googleNeedsKeys() async {
        let provider = GoogleProvider(settings: SearchSettings())
        do {
            _ = try await provider.search(keyword: "cats", keywords: ["cats"], count: 3)
            #expect(Bool(false), "expected missing-configuration error")
        } catch SearchError.missingConfiguration {
            // expected
        } catch {
            #expect(Bool(false), "wrong error: \(error)")
        }
    }

    @Test("Pixabay URL carries key, photo type and clamps per_page")
    func pixabayURL() {
        let first = ProviderURLs.pixabay(keyword: "nature", count: 24, apiKey: "K")
        let s = first.absoluteString
        #expect(s.contains("pixabay.com/api/"))
        #expect(s.contains("key=K"))
        #expect(s.contains("image_type=photo"))
        #expect(s.contains("per_page=24"))
        #expect(!s.contains("&page="))
        let rotated = ProviderURLs.pixabay(keyword: "nature", count: 9999, apiKey: "K", page: 3)
        #expect(rotated.absoluteString.contains("&page=3"))
        #expect(rotated.absoluteString.contains("per_page=200"))
    }

    @Test("Pixabay parser prefers fullHD URL and builds credit from user")
    func parsePixabay() throws {
        let json = """
        {"hits":[
          {"tags":"mountain, lake","fullHDURL":"https://cdn.example/full.jpg","largeImageURL":"https://cdn.example/large.jpg","webformatURL":"https://cdn.example/web.jpg","pageURL":"https://pixabay.example/photos/1","user":"Kai"},
          {"tags":"sea","webformatURL":"https://cdn.example/sea.jpg","user":""},
          {"tags":"broken"}
        ]}
        """
        let photos = try ProviderParsers.parsePixabay(Data(json.utf8))
        #expect(photos.count == 2)
        #expect(photos.first?.remoteURL.absoluteString == "https://cdn.example/full.jpg")
        #expect(photos.first?.credit == "Pixabay \u{00B7} Kai")
        #expect(photos.first?.providerID == "pixabay")
        #expect(photos.last?.remoteURL.absoluteString == "https://cdn.example/sea.jpg")
    }

    @Test("Pixabay provider without API key throws a configuration error")
    func pixabayNeedsKey() async {
        let provider = PixabayProvider(settings: SearchSettings())
        do {
            _ = try await provider.search(keyword: "nature", keywords: ["nature"], count: 3)
            #expect(Bool(false), "expected missing-configuration error")
        } catch SearchError.missingConfiguration {
            // expected
        } catch {
            #expect(Bool(false), "wrong error: \(error)")
        }
    }
}

@MainActor
struct ImageCacheStoreTests {
    /// 1×1 transparent PNG.
    private let png1x1 = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=")!

    private func tempStore() throws -> ImageCacheStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoMotionCache-\(UUID().uuidString)", isDirectory: true)
        return ImageCacheStore(baseURL: dir)
    }

    @Test("store then cache-first lookup by remote URL")
    func storeAndLookup() throws {
        let store = try tempStore()
        let theme = PhotoTheme(id: "ocean", name: "海洋", keywordsText: "ocean, sea")
        let remote = RemotePhoto(
            remoteURL: URL(string: "https://example.com/sea.png")!,
            title: "Sea", credit: "Jane", sourcePageURL: nil, providerID: "openverse"
        )
        let entry = try store.store(data: png1x1, remote: remote, theme: theme)
        #expect(entry.fileName.hasSuffix(".png"))
        #expect(store.cachedFileURL(for: remote.remoteURL) != nil)
        #expect(store.count == 1)
        #expect(store.totalBytes == png1x1.count)
        let forTheme = store.entries(for: theme)
        #expect(forTheme.count == 1)
        #expect(forTheme.first?.credit == "Jane")
    }

    @Test("index persists across store instances; clearAll empties")
    func persistenceAndClear() throws {
        let store = try tempStore()
        let theme = PhotoTheme(id: "city", name: "城市", keywordsText: "city")
        let remote = RemotePhoto(
            remoteURL: URL(string: "https://example.com/city.jpg")!,
            title: "City", credit: nil, sourcePageURL: nil, providerID: "wikimedia"
        )
        _ = try store.store(data: png1x1, remote: remote, theme: theme)

        let reloaded = ImageCacheStore(baseURL: store.baseURL)
        #expect(reloaded.count == 1)
        #expect(reloaded.cachedFileURL(for: remote.remoteURL) != nil)

        reloaded.clearAll()
        #expect(reloaded.count == 0)
        #expect(reloaded.cachedFileURL(for: remote.remoteURL) == nil)
    }

    @Test("prune evicts oldest over budget; 0 means unlimited")
    func prune() throws {
        let store = try tempStore()
        let theme = PhotoTheme(id: "stars", name: "星空", keywordsText: "stars")
        for i in 0..<3 {
            let remote = RemotePhoto(
                remoteURL: URL(string: "https://example.com/s\(i).png")!,
                title: "S\(i)", credit: nil, sourcePageURL: nil, providerID: "openverse"
            )
            _ = try store.store(data: png1x1, remote: remote, theme: theme)
        }
        store.prune(maxBytes: 0)
        #expect(store.count == 3)
        store.prune(maxBytes: png1x1.count) // room for exactly one
        #expect(store.count == 1)
    }

    @Test("non-image data is rejected")
    func rejectsInvalidImage() throws {
        let store = try tempStore()
        let theme = PhotoTheme(id: "x", name: "X", keywordsText: "x")
        let remote = RemotePhoto(
            remoteURL: URL(string: "https://example.com/fake.jpg")!,
            title: "Fake", credit: nil, sourcePageURL: nil, providerID: "openverse"
        )
        #expect(throws: SearchError.self) {
            _ = try store.store(data: Data("not an image".utf8), remote: remote, theme: theme)
        }
        #expect(store.count == 0)
    }

    @Test("cache key is stable per URL and distinct per URL")
    func keyStable() {
        let a = URL(string: "https://example.com/a.jpg")!
        let b = URL(string: "https://example.com/b.jpg")!
        #expect(ImageCacheStore.key(for: a) == ImageCacheStore.key(for: a))
        #expect(ImageCacheStore.key(for: a) != ImageCacheStore.key(for: b))
        #expect(ImageCacheStore.key(for: a).count == 64) // SHA-256 hex
    }
}
