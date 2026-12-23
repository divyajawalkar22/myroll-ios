import Foundation
import Photos

/// A photo or video in the user's library. Android equivalent: `MediaItem`.
struct MediaItem: Identifiable, Hashable {
    let asset: PHAsset

    var id: String { asset.localIdentifier }
    var isVideo: Bool { asset.mediaType == .video }
    var isLivePhoto: Bool { asset.mediaSubtypes.contains(.photoLive) }
    var isFavorite: Bool { asset.isFavorite }
    var duration: TimeInterval { asset.duration }
    var date: Date? { asset.creationDate ?? asset.modificationDate }
    var pixelSize: CGSize { CGSize(width: asset.pixelWidth, height: asset.pixelHeight) }

    static func == (lhs: MediaItem, rhs: MediaItem) -> Bool {
        lhs.id == rhs.id && lhs.asset.isFavorite == rhs.asset.isFavorite
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// An album. Android albums are folders; on iOS they are PHAssetCollections and an item can be in several.
struct MediaAlbum: Identifiable, Hashable {
    let collection: PHAssetCollection
    let count: Int
    let cover: PHAsset?
    /// The newest few items, for the stack of photos on Albums.
    var recent: [PHAsset] = []

    var id: String { collection.localIdentifier }
    var title: String { collection.localizedTitle ?? "Untitled" }
    /// True for albums the user made (items can be added or removed). Smart albums are read-only.
    var isEditable: Bool { collection.assetCollectionType == .album && !isShared && collection.canPerform(.addContent) }
    /// iCloud Shared Album (view-only for apps).
    var isShared: Bool { collection.assetCollectionSubtype == .albumCloudShared }

    static func == (lhs: MediaAlbum, rhs: MediaAlbum) -> Bool {
        lhs.id == rhs.id && lhs.count == rhs.count && lhs.cover?.localIdentifier == rhs.cover?.localIdentifier
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum MediaFilter: String, CaseIterable, Identifiable {
    case all = "All", photos = "Photos", videos = "Videos"
    var id: String { rawValue }

    func apply(_ items: [MediaItem]) -> [MediaItem] {
        switch self {
        case .all: return items
        case .photos: return items.filter { !$0.isVideo }
        case .videos: return items.filter(\.isVideo)
        }
    }
}

enum MediaSortOrder: String, CaseIterable, Identifiable {
    case newest = "Newest first", oldest = "Oldest first", largest = "Largest first", smallest = "Smallest first"
    case shuffle = "Shuffle"
    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .newest: return "Newest"
        case .oldest: return "Oldest"
        case .largest: return "Largest"
        case .smallest: return "Smallest"
        case .shuffle: return "Shuffle"
        }
    }

    var usesSizes: Bool { self == .largest || self == .smallest }
    var isByDate: Bool { self == .newest || self == .oldest }

    /// `items` must already be newest first (PhotoLibrary always fetches in that order),
    /// so this avoids re-sorting large libraries on every screen update.
    func apply(_ items: [MediaItem], shuffleSeed: Int = 0, size: (MediaItem) -> Int64? = { _ in nil }) -> [MediaItem] {
        switch self {
        case .newest: return items
        case .oldest: return items.reversed()
        case .largest: return SizeOrder.apply(items, largestFirst: true, size: size)
        case .smallest: return SizeOrder.apply(items, largestFirst: false, size: size)
        case .shuffle: return Shuffle.apply(items, seed: shuffleSeed, id: \.id)
        }
    }
}

/// The tabs, in the order the bar shows them. Sort sits in the middle as the main action.
enum AppTab: String, CaseIterable, Identifiable {
    case home, search, sort, albums, you
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .sort: return "Sort"
        case .search: return "Search"
        case .albums: return "Albums"
        case .you: return "You"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .sort: return "arrow.up.arrow.down"
        case .search: return "magnifyingglass"
        case .albums: return "photo.on.rectangle"
        case .you: return "person"
        }
    }

    var selectedIcon: String {
        switch self {
        case .home: return "house.fill"
        case .albums: return "photo.fill.on.rectangle.fill"
        case .you: return "person.fill"
        case .search, .sort: return icon
        }
    }
}
