import Foundation

/// Pure planning logic for background gallery updates (unit-testable):
/// merging freshly fetched theme photos into the live playlist, diffing a
/// watched folder, and deciding whether an automatic theme refresh is due.
nonisolated enum GalleryUpdatePlanner {
    /// Append new items whose id is not already present; existing order
    /// (and the currently displayed photo) is never disturbed.
    static func merged(existing: [PhotoItem], newItems: [PhotoItem]) -> (items: [PhotoItem], addedCount: Int) {
        var seen = Set(existing.map(\.id))
        var result = existing
        var added = 0
        for item in newItems where seen.insert(item.id).inserted {
            result.append(item)
            added += 1
        }
        return (result, added)
    }

    /// Insert fresh items right after the currently displayed photo so new
    /// pictures appear within one interval instead of at the playlist end,
    /// de-duplicated by id. Past `maxItems`, the oldest entries are dropped
    /// from the front — but only when the current photo survives the trim;
    /// otherwise trimming is skipped rather than moving the viewer.
    static func mergedAfterCurrent(
        existing: [PhotoItem],
        newItems: [PhotoItem],
        currentIndex: Int,
        maxItems: Int
    ) -> (items: [PhotoItem], addedCount: Int, currentIndex: Int) {
        var seen = Set(existing.map(\.id))
        let fresh = newItems.filter { seen.insert($0.id).inserted }
        guard !fresh.isEmpty else { return (existing, 0, currentIndex) }
        var result = existing
        let insertAt = min(max(currentIndex + 1, 0), result.count)
        result.insert(contentsOf: fresh, at: insertAt)
        var idx = min(max(currentIndex, 0), result.count - 1)
        if result.count > maxItems {
            let overflow = result.count - maxItems
            if idx >= overflow {
                result.removeFirst(overflow)
                idx -= overflow
            }
        }
        return (result, fresh.count, idx)
    }

    /// Paths added/removed between two folder scans.
    static func folderChanges(previous: Set<String>, current: Set<String>) -> (added: Set<String>, removed: Set<String>) {
        (current.subtracting(previous), previous.subtracting(current))
    }

    /// Whether the automatic theme refresh should fire now.
    static func shouldAutoRefresh(
        now: Date,
        nextRefreshAt: Date?,
        intervalMinutes: Int,
        enabled: Bool,
        hasTheme: Bool,
        isBusy: Bool
    ) -> Bool {
        guard enabled, intervalMinutes > 0, hasTheme, !isBusy, let nextRefreshAt else { return false }
        return now >= nextRefreshAt
    }

    static func nextRefreshDate(from date: Date, intervalMinutes: Int) -> Date? {
        guard intervalMinutes > 0 else { return nil }
        return date.addingTimeInterval(TimeInterval(intervalMinutes) * 60)
    }
}
