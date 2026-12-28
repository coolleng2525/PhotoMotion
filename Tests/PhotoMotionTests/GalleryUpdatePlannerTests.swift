import Foundation
import Testing
@testable import PhotoMotionApp

@MainActor
struct GalleryUpdatePlannerTests {
    private func item(_ id: String) -> PhotoItem {
        PhotoItem(id: id, url: nil, title: id)
    }

    @Test("merge appends only new ids, preserving existing order")
    func mergeAppendsNewOnly() {
        let result = GalleryUpdatePlanner.merged(
            existing: ["a", "b"].map(item),
            newItems: ["b", "c", "a", "d"].map(item)
        )
        #expect(result.items.map(\.id) == ["a", "b", "c", "d"])
        #expect(result.addedCount == 2)
    }

    @Test("merge with all duplicates adds nothing")
    func mergeNoNew() {
        let result = GalleryUpdatePlanner.merged(
            existing: ["a"].map(item),
            newItems: ["a", "a"].map(item)
        )
        #expect(result.items.map(\.id) == ["a"])
        #expect(result.addedCount == 0)
    }

    @Test("folder changes diff added and removed paths")
    func folderDiff() {
        let changes = GalleryUpdatePlanner.folderChanges(
            previous: ["/a.jpg", "/b.jpg", "/c.jpg"],
            current: ["/b.jpg", "/d.jpg"]
        )
        #expect(changes.added == ["/d.jpg"])
        #expect(changes.removed == ["/a.jpg", "/c.jpg"])
    }

    @Test("auto-refresh fires only when enabled, due, themed, and idle")
    func autoRefreshGating() {
        let now = Date(timeIntervalSince1970: 10_000)
        let due = now.addingTimeInterval(-1)
        let future = now.addingTimeInterval(3600)

        #expect(GalleryUpdatePlanner.shouldAutoRefresh(
            now: now, nextRefreshAt: due, intervalHours: 6,
            enabled: true, hasTheme: true, isBusy: false))
        #expect(!GalleryUpdatePlanner.shouldAutoRefresh(
            now: now, nextRefreshAt: due, intervalHours: 6,
            enabled: false, hasTheme: true, isBusy: false))
        #expect(!GalleryUpdatePlanner.shouldAutoRefresh(
            now: now, nextRefreshAt: due, intervalHours: 0,
            enabled: true, hasTheme: true, isBusy: false))
        #expect(!GalleryUpdatePlanner.shouldAutoRefresh(
            now: now, nextRefreshAt: due, intervalHours: 6,
            enabled: true, hasTheme: false, isBusy: false))
        #expect(!GalleryUpdatePlanner.shouldAutoRefresh(
            now: now, nextRefreshAt: due, intervalHours: 6,
            enabled: true, hasTheme: true, isBusy: true))
        #expect(!GalleryUpdatePlanner.shouldAutoRefresh(
            now: now, nextRefreshAt: future, intervalHours: 6,
            enabled: true, hasTheme: true, isBusy: false))
        #expect(!GalleryUpdatePlanner.shouldAutoRefresh(
            now: now, nextRefreshAt: nil, intervalHours: 6,
            enabled: true, hasTheme: true, isBusy: false))
    }

    @Test("next refresh date honors interval and off state")
    func nextDate() {
        let start = Date(timeIntervalSince1970: 0)
        #expect(GalleryUpdatePlanner.nextRefreshDate(from: start, intervalHours: 6) == Date(timeIntervalSince1970: 21_600))
        #expect(GalleryUpdatePlanner.nextRefreshDate(from: start, intervalHours: 0) == nil)
    }

    @Test("older settings payloads default background updating on, 6h, folder watch on")
    func backgroundDefaultsBackwardCompatible() throws {
        let oldJSON = Data(#"{"defaultProviderRaw":"auto"}"#.utf8)
        let decoded = try JSONDecoder().decode(SearchSettings.self, from: oldJSON)
        #expect(decoded.backgroundUpdateEnabled == true)
        #expect(decoded.autoRefreshIntervalHours == 6)
        #expect(decoded.watchFolderEnabled == true)
    }
}
