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
    enum Access: Equatable { case notDetermined, denied, limited, full }

    private(set) var access: Access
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
    /// MyRoll Trash: asset id -> date trashed. iOS apps cannot restore from "Recently Deleted",
    /// so MyRoll keeps its own recoverable trash and only deletes for real when the user empties it.
    private(set) var trashed: [String: Date] = [:]
    private(set) var recentAlbumIDs: [String] = []

    let imageManager = PHCachingImageManager()
    @ObservationIgnored private var observer: LibraryObserver?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var isIndexingNames = false
    @ObservationIgnored private var albumNameCache: [String: String] = [:]
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let trash = "myroll.trash.v1"
        static let recentAlbums = "myroll.recentAlbums.v1"
    }

    init() {
        access = Self.map(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        if let data = defaults.data(forKey: Keys.trash),
           let decoded = try? JSONDecoder().decode([String: Date].self, from: data) {
            trashed = decoded
        }
        recentAlbumIDs = defaults.stringArray(forKey: Keys.recentAlbums) ?? []
        if canRead { start() }
    }

    var canRead: Bool { access == .full || access == .limited }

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

    private static func map(_ status: PHAuthorizationStatus) -> Access {
        switch status {
        case .authorized: return .full
        case .limited: return .limited
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    private func start() {
        if observer == nil {
            observer = LibraryObserver { [weak self] in self?.scheduleReload() }
        }
        reload()
    }

    // MARK: Loading

    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.reload()
        }
    }

    func reload() {
        guard canRead else { return }
        let result = PHAsset.fetchAssets(with: Self.mediaOptions())
        var list: [MediaItem] = []
        list.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in list.append(MediaItem(asset: asset)) }
        allItems = list
        var byID: [String: MediaItem] = [:]
        for item in list { byID[item.id] = item }
        itemsByID = byID

        // Forget trash entries for items that no longer exist (deleted elsewhere).
        let stale = trashed.keys.filter { byID[$0] == nil }
        if !stale.isEmpty {
            for id in stale { trashed.removeValue(forKey: id) }
            saveTrash()
        }
        refreshVisibleItems()

        userAlbums = fetchCollections(type: .album, subtype: .albumRegular)
        smartAlbums = [
            PHAssetCollectionSubtype.smartAlbumFavorites, .smartAlbumVideos, .smartAlbumScreenshots,
            .smartAlbumSelfPortraits, .smartAlbumPanoramas, .smartAlbumLivePhotos,
        ]
        .flatMap { fetchCollections(type: .smartAlbum, subtype: $0) }
        .filter { $0.count > 0 }
        sharedAlbums = fetchCollections(type: .album, subtype: .albumCloudShared)
        albumNameCache = [:]
        revision += 1
    }

    func isTrashed(_ id: String) -> Bool { trashed[id] != nil }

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
        items = trashed.isEmpty ? allItems : allItems.filter { trashed[$0.id] == nil }
    }

    private static func mediaOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(
            format: "mediaType == %d || mediaType == %d",
            PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue
        )
        return options
    }

    private func fetchCollections(type: PHAssetCollectionType, subtype: PHAssetCollectionSubtype) -> [MediaAlbum] {
        let collections = PHAssetCollection.fetchAssetCollections(with: type, subtype: subtype, options: nil)
        var albums: [MediaAlbum] = []
        collections.enumerateObjects { collection, _, _ in
            let assets = PHAsset.fetchAssets(in: collection, options: Self.mediaOptions())
            albums.append(MediaAlbum(collection: collection, count: assets.count, cover: assets.firstObject))
        }
        return albums
    }

    /// Items in an album, newest first, excluding MyRoll Trash.
    func items(in album: MediaAlbum) -> [MediaItem] {
        let result = PHAsset.fetchAssets(in: album.collection, options: Self.mediaOptions())
        var list: [MediaItem] = []
        result.enumerateObjects { asset, _, _ in
            if self.trashed[asset.localIdentifier] == nil { list.append(MediaItem(asset: asset)) }
        }
        return list
    }

    /// Latest copy of an item (PHAsset objects are snapshots, e.g. after a favorite change).
    func current(_ item: MediaItem) -> MediaItem { itemsByID[item.id] ?? item }

    var favorites: [MediaItem] { items.filter(\.isFavorite) }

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
    /// This is the iOS version of Android's "move to folder".
    func move(_ items: [MediaItem], from source: MediaAlbum?, to destination: MediaAlbum) async throws {
        let assets = items.map(\.asset) as NSArray
        let destinationCollection = destination.collection
        let sourceCollection = (source?.isEditable == true && source?.id != destination.id) ? source?.collection : nil
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: destinationCollection)?.addAssets(assets)
            if let sourceCollection {
                PHAssetCollectionChangeRequest(for: sourceCollection)?.removeAssets(assets)
            }
        }
        markRecent(destination)
    }

    /// Reverses `move`.
    func undoMove(_ items: [MediaItem], from source: MediaAlbum?, to destination: MediaAlbum) async throws {
        let assets = items.map(\.asset) as NSArray
        let destinationCollection = destination.collection
        let sourceCollection = (source?.isEditable == true && source?.id != destination.id) ? source?.collection : nil
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: destinationCollection)?.removeAssets(assets)
            if let sourceCollection {
                PHAssetCollectionChangeRequest(for: sourceCollection)?.addAssets(assets)
            }
        }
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
            .filter { trashed[$0.id] != nil }
            .sorted { (trashed[$0.id] ?? .distantPast) > (trashed[$1.id] ?? .distantPast) }
    }

    func moveToTrash(_ items: [MediaItem]) {
        let now = Date()
        for item in items { trashed[item.id] = now }
        saveTrash()
        refreshVisibleItems()
        revision += 1
    }

    func restore(_ items: [MediaItem]) {
        for item in items { trashed.removeValue(forKey: item.id) }
        saveTrash()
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
        for item in items { trashed.removeValue(forKey: item.id) }
        saveTrash()
        reload()
    }

    private func saveTrash() {
        if let data = try? JSONEncoder().encode(trashed) {
            defaults.set(data, forKey: Keys.trash)
        }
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

enum LibraryError: LocalizedError {
    case noFile
    var errorDescription: String? { "This item has no file that can be shared." }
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
