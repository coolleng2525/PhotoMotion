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

    /// Paths added/removed between two folder scans.
    static func folderChanges(previous: Set<String>, current: Set<String>) -> (added: Set<String>, removed: Set<String>) {
        (current.subtracting(previous), previous.subtracting(current))
    }

    /// Whether the automatic theme refresh should fire now.
    static func shouldAutoRefresh(
        now: Date,
        nextRefreshAt: Date?,
        intervalHours: Int,
        enabled: Bool,
        hasTheme: Bool,
        isBusy: Bool
    ) -> Bool {
        guard enabled, intervalHours > 0, hasTheme, !isBusy, let nextRefreshAt else { return false }
        return now >= nextRefreshAt
    }

    static func nextRefreshDate(from date: Date, intervalHours: Int) -> Date? {
        guard intervalHours > 0 else { return nil }
        return date.addingTimeInterval(TimeInterval(intervalHours) * 3600)
    }
}
