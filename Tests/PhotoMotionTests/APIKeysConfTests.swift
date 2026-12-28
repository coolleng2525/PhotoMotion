import Testing
@testable import PhotoMotionApp

struct APIKeysConfTests {
    @Test("conf parser reads KEY=value, comments, quotes, case-insensitive keys")
    func parseConf() {
        let text = """
        # comment

        PIXABAY_API_KEY = abc123
        google_api_key="g-key"
        GOOGLE_CX='cx-1'
        UNKNOWN_THING=zzz
        UNSPLASH_ACCESS_KEY=
        BROKENLINE
        """
        let keys = APIKeysConf.parse(text)
        #expect(keys.pixabayAPIKey == "abc123")
        #expect(keys.googleAPIKey == "g-key")
        #expect(keys.googleCX == "cx-1")
        #expect(keys.unsplashAccessKey == "")
    }

    @Test("conf keys override settings only when non-empty")
    func mergedOverrides() {
        var settings = SearchSettings()
        settings.pixabayAPIKey = "ui-pixabay"
        settings.googleAPIKey = "ui-google"
        var keys = APIKeysConf.Keys()
        keys.googleAPIKey = "conf-google"
        let merged = APIKeysConf.merged(into: settings, keys: keys)
        #expect(merged.googleAPIKey == "conf-google")
        #expect(merged.pixabayAPIKey == "ui-pixabay")
    }
}
