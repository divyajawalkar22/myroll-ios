import Foundation
import Observation

/// Works out what Home shows, away from the main thread, whenever the library or the shuffle changes.
@MainActor
@Observable
final class HomeModel {
    struct Content: Sendable {
        var memories: [HomeMemory] = []
        var perDay: [Date: RollCount] = [:]
        /// The newest item taken today, or the newest of all.
        var todayCoverID: String?
        /// When the newest item of today was taken. Zero when there is none.
        var latestToday: Double = 0
        var surpriseCoverID: String?
        /// Changes when favorites are added or removed.
        var favoritesKey = ""
    }

    /// Nil until the first result is ready.
    private(set) var content: Content?

    func load(_ items: [MediaItem], seed: Int) async {
        let source = ItemList(items: items)
        let result = await Task.detached(priority: .userInitiated) { Self.make(source.items, seed: seed) }.value
        if !Task.isCancelled { content = result }
    }

    /// PHAsset can be read from any thread, but Swift doesn't know that.
    private struct ItemList: @unchecked Sendable {
        let items: [MediaItem]
    }

    private nonisolated static func make(_ items: [MediaItem], seed: Int) -> Content {
        let entries = items.map {
            HomeEntry(id: $0.id, date: $0.date, isVideo: $0.isVideo, isFavorite: $0.isFavorite,
                      isScreenshot: $0.asset.mediaSubtypes.contains(.photoScreenshot))
        }
        var content = Content()
        content.memories = HomeMemory.build(from: entries, seed: seed)
        content.perDay = RollCount.perDay(entries)
        let newestToday = entries.first { $0.date.map(Calendar.current.isDateInToday) ?? false }
        content.todayCoverID = (newestToday ?? entries.first)?.id
        content.latestToday = newestToday?.date?.timeIntervalSinceReferenceDate ?? 0
        content.surpriseCoverID = (entries.filter { !$0.isVideo }.randomElement() ?? entries.first)?.id
        let favorites = entries.filter(\.isFavorite)
        content.favoritesKey = "\(favorites.count)-\(favorites.reduce(UInt64(0)) { $0 ^ Shuffle.rank($1.id, seed: 0) })"
        return content
    }
}
