import Foundation
import Observation
import Photos
import PhotosUI
import UIKit

/// The app's single source of truth for photos, videos and albums.
/// iOS counterpart of Android `MediaStoreRepository`, built on PhotoKit.
@MainActor
@Observable
final class PhotoLibrary {
    enum Access: Equatable {
        case notDetermined, denied, limited, full
        /// Screen Time or a work profile blocks access. The user can't change it in Settings.
        case restricted
    }

    private(set) var access: Access
    /// False until the library was read for the first time.
    private(set) var hasLoaded = false
    /// Every photo and video, newest first (including items in MyRoll Trash).
    private(set) var allItems: [MediaItem] = []
    /// `allItems` minus MyRoll Trash. This is what the app shows.
    private(set) var items: [MediaItem] = []
    private(set) var itemsByID: [String: MediaItem] = [:]
    private(set) var userAlbums: [MediaAlbum] = []
    private(set) var smartAlbums: [MediaAlbum] = []
    /// iCloud Shared Albums. iOS keeps these outside the main library, so they are fetched separately.
    /// Apps can view them but cannot favorite, delete or move their items.
    private(set) var sharedAlbums: [MediaAlbum] = []
    /// Original file names by asset id, built in the background the first time Search needs them.
    private(set) var fileNames: [String: String] = [:]
    /// Increments after every reload so views can refetch derived data (e.g. album contents).
    private(set) var revision = 0
    /// MyRoll Trash. iOS apps cannot restore from "Recently Deleted",
    /// so MyRoll keeps its own recoverable trash and only deletes for real when the user empties it.
    private(set) var trash = TrashLedger()
    private(set) var recentAlbumIDs: [String] = []

    let imageManager = PHCachingImageManager()
    @ObservationIgnored private var observer: LibraryObserver?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var reloadCount = 0
    @ObservationIgnored private var isIndexingNames = false
    @ObservationIgnored private var albumNameCache: [String: String] = [:]
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let recentAlbums = "myroll.recentAlbums.v1"
    }

    init() {
        access = Self.map(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        recentAlbumIDs = defaults.stringArray(forKey: Keys.recentAlbums) ?? []
        if canRead { start() }
    }

    var canRead: Bool { access == .full || access == .limited }
    /// iOS hides the user's albums from apps that can see only selected photos, and won't let them create any.
    var canUseAlbums: Bool { access == .full }

    // MARK: Access

    func requestAccess() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        access = Self.map(status)
        if canRead { start() }
    }

    func refreshAccessStatus() {
        let newAccess = Self.map(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        guard newAccess != access else { return }
        access = newAccess
        if canRead { start() }
    }

    /// Lets a user with "Limited" access pick more photos.
    func presentLimitedPicker() {
        guard let root = UIApplication.shared.topViewController else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: root)
    }

    static func map(_ status: PHAuthorizationStatus) -> Access {
        #if DEBUG
        // CI screenshots of states that a simulator can't be put in from outside.
        switch UserDefaults.standard.string(forKey: "screenshotAccess") {
        case "limited": return .limited
        case "denied": return .denied
        default: break
        }
        #endif
        switch status {
        case .authorized: return .full
        case .limited: return .limited
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        default: return .denied
        }
    }

    private func start() {
        if observer == nil {
            observer = LibraryObserver { [weak self] in self?.scheduleReload() }
        }
        refresh()
    }

    // MARK: Loading

    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            await self?.reloadInBackground()
        }
    }

    /// Reads the library again without blocking the screen.
    func refresh() {
        Task { await reloadInBackground() }
    }

    private func reloadInBackground() async {
        guard canRead else { return }
        reloadCount += 1
        let current = reloadCount
        let snapshot = await Task.detached(priority: .userInitiated) { LibrarySnapshot.fetch() }.value
        // A newer reload started meanwhile, so this result may be out of date.
        guard current == reloadCount else { return }
        apply(snapshot)
    }

    /// For changes that need the new library right away, such as using an album just created.
    private func reload() {
        guard canRead else { return }
        reloadCount += 1
        apply(LibrarySnapshot.fetch())
    }

    private func apply(_ snapshot: LibrarySnapshot) {
        allItems = snapshot.items
        itemsByID = snapshot.itemsByID
        userAlbums = snapshot.userAlbums
        smartAlbums = snapshot.smartAlbums
        sharedAlbums = snapshot.sharedAlbums
        albumNameCache = [:]
        refreshVisibleItems()
        hasLoaded = true
        revision += 1
    }

    func isTrashed(_ id: String) -> Bool { trash.contains(id) }

    /// Name of the first user album containing the item, shown as "In {album}" in the viewer.
    func albumName(for item: MediaItem) -> String? {
        if let cached = albumNameCache[item.id] { return cached.isEmpty ? nil : cached }
        let collections = PHAssetCollection.fetchAssetCollectionsContaining(item.asset, with: .album, options: nil)
        let name = collections.firstObject?.localizedTitle ?? ""
        albumNameCache[item.id] = name
        return name.isEmpty ? nil : name
    }

    /// Builds the file-name index used by Search. Runs once in the background.
    func buildFileNameIndex() {
        guard !isIndexingNames, fileNames.count < allItems.count else { return }
        isIndexingNames = true
        let assets = allItems.map(\.asset)
        Task.detached(priority: .utility) { [weak self] in
            var names: [String: String] = [:]
            names.reserveCapacity(assets.count)
            for asset in assets {
                if let name = PHAssetResource.assetResources(for: asset).first?.originalFilename {
                    names[asset.localIdentifier] = name
                }
            }
            await self?.finishIndexing(names)
        }
    }

    private func finishIndexing(_ names: [String: String]) {
        fileNames = names
        isIndexingNames = false
    }

    private func refreshVisibleItems() {
        items = trash.entries.isEmpty ? allItems : allItems.filter { !trash.contains($0.id) }
    }

    /// Items in an album, newest first, excluding MyRoll Trash.
    func items(in album: MediaAlbum) -> [MediaItem] {
        let result = PHAsset.fetchAssets(in: album.collection, options: LibrarySnapshot.mediaOptions())
        var list: [MediaItem] = []
        result.enumerateObjects { asset, _, _ in
            if !self.trash.contains(asset.localIdentifier) { list.append(MediaItem(asset: asset)) }
        }
        return list
    }

    /// Latest copy of an item (PHAsset objects are snapshots, e.g. after a favorite change).
    func current(_ item: MediaItem) -> MediaItem { itemsByID[item.id] ?? item }

    var favorites: [MediaItem] { items.filter(\.isFavorite) }

    /// Screenshots older than 30 days, newest first. Same rule as Android `oldScreenshots`.
    func oldScreenshots(now: Date = Date()) -> [MediaItem] {
        let limit = now.addingTimeInterval(-30 * 24 * 60 * 60)
        return items.filter { $0.asset.mediaSubtypes.contains(.photoScreenshot) && ($0.date ?? now) < limit }
    }

    // MARK: Favorite

    func setFavorite(_ item: MediaItem, _ isFavorite: Bool) async throws {
        let asset = item.asset
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest(for: asset).isFavorite = isFavorite
        }
    }

    // MARK: Albums

    var recentAlbums: [MediaAlbum] {
        let byID = Dictionary(uniqueKeysWithValues: userAlbums.map { ($0.id, $0) })
        let recent = recentAlbumIDs.compactMap { byID[$0] }
        let rest = userAlbums.filter { !recentAlbumIDs.contains($0.id) }
        return Array((recent + rest).prefix(3))
    }

    func album(withID id: String) -> MediaAlbum? {
        userAlbums.first { $0.id == id } ?? sharedAlbums.first { $0.id == id } ?? smartAlbums.first { $0.id == id }
    }

    private func markRecent(_ album: MediaAlbum) {
        recentAlbumIDs = Array(([album.id] + recentAlbumIDs.filter { $0 != album.id }).prefix(12))
        defaults.set(recentAlbumIDs, forKey: Keys.recentAlbums)
    }

    /// Adds items to `destination`, and removes them from `source` when it is an editable album.
    /// This is the iOS version of Android's "move to folder". Pass the result to `undoMove`.
    @discardableResult
    func move(_ items: [MediaItem], from source: MediaAlbum?, to destination: MediaAlbum) async throws -> MoveRecord {
        let sourceCollection = (source?.isEditable == true && source?.id != destination.id) ? source?.collection : nil
        let plan = MovePlan.make(
            itemIDs: items.map(\.id),
            destinationIDs: Self.assetIDs(in: destination.collection),
            sourceIDs: sourceCollection.map { Self.assetIDs(in: $0) }
        )
        let assets = Dictionary(items.map { ($0.id, $0.asset) }, uniquingKeysWith: { first, _ in first })
        let record = MoveRecord(
            added: plan.added.compactMap { assets[$0] },
            removed: plan.removed.compactMap { assets[$0] },
            destination: destination.collection,
            source: sourceCollection
        )
        try await Self.change(
            adding: record.added, to: record.destination, removing: record.removed, from: record.source
        )
        markRecent(destination)
        return record
    }

    /// Reverses exactly what `move` changed.
    func undoMove(_ record: MoveRecord) async throws {
        try await Self.change(
            adding: record.removed, to: record.source, removing: record.added, from: record.destination
        )
    }

    private static func change(
        adding added: [PHAsset], to target: PHAssetCollection?, removing removed: [PHAsset], from origin: PHAssetCollection?
    ) async throws {
        guard !(added.isEmpty && removed.isEmpty) else { return }
        try await PHPhotoLibrary.shared().performChanges {
            if let target, !added.isEmpty {
                PHAssetCollectionChangeRequest(for: target)?.addAssets(added as NSArray)
            }
            if let origin, !removed.isEmpty {
                PHAssetCollectionChangeRequest(for: origin)?.removeAssets(removed as NSArray)
            }
        }
    }

    private static func assetIDs(in collection: PHAssetCollection) -> Set<String> {
        var ids = Set<String>()
        PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
        return ids
    }

    func createAlbum(named name: String) async throws -> MediaAlbum? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let box = IdentifierBox()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: trimmed)
            box.value = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        reload()
        guard let id = box.value else { return nil }
        return userAlbums.first { $0.id == id }
    }

    // MARK: MyRoll Trash

    var trashedItems: [MediaItem] {
        allItems
            .filter { trash.contains($0.id) }
            .sorted { (trash.date(of: $0.id) ?? .distantPast) > (trash.date(of: $1.id) ?? .distantPast) }
    }

    func moveToTrash(_ items: [MediaItem]) {
        trash.add(items.map(\.id))
        refreshVisibleItems()
        revision += 1
    }

    func restore(_ items: [MediaItem]) {
        trash.remove(items.map(\.id))
        refreshVisibleItems()
        revision += 1
    }

    /// Deletes items from the iPhone. iOS shows its own confirmation and keeps them
    /// in Photos > Recently Deleted for 30 days.
    func deletePermanently(_ items: [MediaItem]) async throws {
        let assets = items.map(\.asset) as NSArray
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        }
        trash.remove(items.map(\.id))
        reload()
    }

    // MARK: Moving to a new iPhone

    /// Every photo and album id saved by this class.
    var referencedIDs: Set<String> { Set(trash.entries.keys).union(recentAlbumIDs) }

    /// Every photo and album id that exists on this iPhone now.
    var presentIDs: Set<String> {
        var ids = Set(itemsByID.keys)
        for album in userAlbums + smartAlbums + sharedAlbums { ids.insert(album.id) }
        return ids
    }

    /// Follows photos and albums whose id changed.
    func remapIDs(_ map: [String: String]) {
        trash.remap(map)
        recentAlbumIDs = IdentityLinks.remapList(recentAlbumIDs, using: map)
        defaults.set(recentAlbumIDs, forKey: Keys.recentAlbums)
        refreshVisibleItems()
        revision += 1
    }

    // MARK: Sharing

    /// Copies the original (or edited) file to a temporary folder so it can be shared.
    func exportForSharing(_ item: MediaItem) async throws -> URL {
        let resources = PHAssetResource.assetResources(for: item.asset)
        let preferred: [PHAssetResourceType] = [.fullSizePhoto, .fullSizeVideo, .photo, .video]
        guard let resource = preferred.lazy.compactMap({ type in resources.first { $0.type == type } }).first
                ?? resources.first else {
            throw LibraryError.noFile
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(resource.originalFilename)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options) { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
        return url
    }
}

/// Everything MyRoll reads from the Photos library in one go. Safe to fetch off the main thread.
private struct LibrarySnapshot: @unchecked Sendable {
    let items: [MediaItem]
    let itemsByID: [String: MediaItem]
    let userAlbums: [MediaAlbum]
    let smartAlbums: [MediaAlbum]
    let sharedAlbums: [MediaAlbum]

    static func fetch() -> LibrarySnapshot {
        let result = PHAsset.fetchAssets(with: mediaOptions())
        var items: [MediaItem] = []
        items.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in items.append(MediaItem(asset: asset)) }

        let smartTypes: [PHAssetCollectionSubtype] = [
            .smartAlbumFavorites, .smartAlbumVideos, .smartAlbumScreenshots,
            .smartAlbumSelfPortraits, .smartAlbumPanoramas, .smartAlbumLivePhotos,
        ]
        return LibrarySnapshot(
            items: items,
            itemsByID: Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
            userAlbums: albums(type: .album, subtype: .albumRegular),
            smartAlbums: smartTypes.flatMap { albums(type: .smartAlbum, subtype: $0) }.filter { $0.count > 0 },
            sharedAlbums: albums(type: .album, subtype: .albumCloudShared)
        )
    }

    /// Photos and videos only, newest first.
    static func mediaOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(
            format: "mediaType == %d || mediaType == %d",
            PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue
        )
        return options
    }

    private static func albums(type: PHAssetCollectionType, subtype: PHAssetCollectionSubtype) -> [MediaAlbum] {
        let collections = PHAssetCollection.fetchAssetCollections(with: type, subtype: subtype, options: nil)
        var albums: [MediaAlbum] = []
        collections.enumerateObjects { collection, _, _ in
            let assets = PHAsset.fetchAssets(in: collection, options: mediaOptions())
            albums.append(MediaAlbum(collection: collection, count: assets.count, cover: assets.firstObject))
        }
        return albums
    }
}

enum LibraryError: LocalizedError {
    case noFile
    var errorDescription: String? { "This item has no file that can be shared." }
}

/// What a move changed, so undo can reverse exactly that.
struct MoveRecord {
    let added: [PHAsset]
    let removed: [PHAsset]
    let destination: PHAssetCollection
    let source: PHAssetCollection?
}

/// Holds a value written inside a PhotoKit change block.
private final class IdentifierBox: @unchecked Sendable {
    var value: String?
}

/// Forwards PhotoKit change notifications to the main thread.
private final class LibraryObserver: NSObject, PHPhotoLibraryChangeObserver {
    private let onChange: @MainActor () -> Void

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    deinit {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in self.onChange() }
    }
}

extension UIApplication {
    /// The view controller currently on screen, used to present system pickers.
    var topViewController: UIViewController? {
        let scene = connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
