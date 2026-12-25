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
    /// Original file names by asset id, filled in the background. Empty text means iOS has no name for it.
    private(set) var fileNames: [String: String] = [:]
    /// Album shown as "In {album}", by asset id. Empty text means the item is in no album.
    private(set) var albumNames: [String: String] = [:]
    /// Increments after every reload so views can refetch derived data (e.g. album contents).
    private(set) var revision = 0
    /// MyRoll Trash. iOS apps cannot restore from "Recently Deleted",
    /// so MyRoll keeps its own recoverable trash and only deletes for real when the user empties it.
    private(set) var trash = TrashLedger(shared: AppGroup.defaults)
    private(set) var recentAlbumIDs: [String] = []

    let sizes = FileSizes()
    let imageManager = PHCachingImageManager()
    @ObservationIgnored private var observer: LibraryObserver?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var reloadCount = 0
    /// The `revision` each album name was read at. Older names stay visible until they are read again.
    @ObservationIgnored private var albumNameRevisions: [String: Int] = [:]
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
        #if DEBUG
        Self.hasAsked = true
        #endif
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

    #if DEBUG
    private static var hasAsked = false
    #endif

    static func map(_ status: PHAuthorizationStatus) -> Access {
        #if DEBUG
        // CI screenshots of states that a simulator can't be put in from outside.
        switch UserDefaults.standard.string(forKey: "screenshotAccess") {
        case "limited": return .limited
        case "denied": return .denied
        // Before Apple's prompt, also on a simulator that already gave access.
        case "ask" where !hasAsked: return .notDetermined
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

    private func apply(_ snapshot: LibrarySnapshot) {
        allItems = snapshot.items
        itemsByID = snapshot.itemsByID
        userAlbums = snapshot.userAlbums
        smartAlbums = snapshot.smartAlbums
        sharedAlbums = snapshot.sharedAlbums
        refreshVisibleItems()
        hasLoaded = true
        revision += 1
    }

    func isTrashed(_ id: String) -> Bool { trash.contains(id) }

    // MARK: Names

    /// File name for showing on screen. Blank until `loadNames` has read it.
    func displayName(of item: MediaItem) -> String {
        guard let name = fileNames[item.id] else { return " " }
        return name.isEmpty ? "Untitled" : name
    }

    /// Nil when the item is in no album, or when that isn't known yet.
    func albumName(of item: MediaItem) -> String? {
        albumNames[item.id].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Reads the file and album names of a few items that are, or soon will be, on screen.
    func loadNames(for items: [MediaItem]) async {
        for item in items {
            guard !Task.isCancelled else { return }
            let asset = item.asset, id = item.id
            if fileNames[id] == nil {
                fileNames[id] = await PhotoReader.read { PhotoReader.fileName(of: asset) }
            }
            guard !Task.isCancelled else { return }
            if albumNameRevisions[id] != revision {
                let readAt = revision
                let name = await PhotoReader.read { PhotoReader.albumName(of: asset) }
                if albumNames[id] != name { albumNames[id] = name }
                albumNameRevisions[id] = readAt
            }
        }
    }

    var hasAllFileNames: Bool { allItems.allSatisfy { fileNames[$0.id] != nil } }

    /// Reads every file name for Search. Stops when its task is cancelled and continues where it left off.
    /// Works in small steps, so names needed on screen don't wait for the whole library.
    func loadAllFileNames() async {
        let missing = allItems.filter { fileNames[$0.id] == nil }.map(\.asset)
        var found: [String: String] = [:]
        for start in stride(from: 0, to: missing.count, by: 10) {
            guard !Task.isCancelled else { break }
            let step = Array(missing[start..<min(start + 10, missing.count)])
            let names = await PhotoReader.read { step.map { ($0.localIdentifier, PhotoReader.fileName(of: $0)) } }
            for (id, name) in names { found[id] = name }
            // Each update redraws the screens that show names, so they come in larger groups.
            if found.count >= 500 {
                fileNames.merge(found) { _, new in new }
                found = [:]
            }
        }
        if !found.isEmpty { fileNames.merge(found) { _, new in new } }
    }

    private func refreshVisibleItems() {
        items = trash.entries.isEmpty ? allItems : allItems.filter { !trash.contains($0.id) }
    }

    /// Items in an album, newest first, excluding MyRoll Trash.
    func loadItems(in album: MediaAlbum) async -> [MediaItem] {
        let collection = album.collection
        let list = await PhotoReader.read {
            var list: [MediaItem] = []
            PHAsset.fetchAssets(in: collection, options: LibrarySnapshot.mediaOptions())
                .enumerateObjects { asset, _, _ in list.append(MediaItem(asset: asset)) }
            return list
        }
        return list.filter { !trash.contains($0.id) }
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
        let target = destination.collection
        let destinationIDs = await PhotoReader.read { Self.assetIDs(in: target) }
        var sourceIDs: Set<String>?
        if let sourceCollection {
            sourceIDs = await PhotoReader.read { Self.assetIDs(in: sourceCollection) }
        }
        let plan = MovePlan.make(
            itemIDs: items.map(\.id),
            destinationIDs: destinationIDs,
            sourceIDs: sourceIDs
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

    private nonisolated static func assetIDs(in collection: PHAssetCollection) -> Set<String> {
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
        await reloadInBackground()
        guard let id = box.value else { return nil }
        if let album = userAlbums.first(where: { $0.id == id }) { return album }
        // Another reload was still running, so the list doesn't have the new album yet.
        let collection = await PhotoReader.read {
            PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
        }
        return collection.map { MediaAlbum(collection: $0, count: 0, cover: nil) }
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
        await reloadInBackground()
        trash.remove(items.map(\.id))
    }

    /// Takes items that moved into Locked off every list at once, before iOS reports the change.
    func forget(_ ids: [String]) {
        let gone = Set(ids)
        allItems.removeAll { gone.contains($0.id) }
        for id in ids {
            itemsByID[id] = nil
            fileNames[id] = nil
            albumNames[id] = nil
        }
        trash.remove(ids)
        refreshVisibleItems()
        revision += 1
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

    /// What the share sheet needs for an item: a Live Photo with its moving part, or a file.
    func shareable(_ item: MediaItem) async throws -> Any {
        if item.isLivePhoto, let photo = await PhotoReader.livePhoto(of: item.asset, original: true) { return photo }
        return try await exportForSharing(item)
    }

    /// Copies the original (or edited) file to a temporary folder so it can be shared.
    func exportForSharing(_ item: MediaItem) async throws -> URL {
        let asset = item.asset
        let resources = await PhotoReader.read { PHAssetResource.assetResources(for: asset) }
        guard let resource = PhotoReader.mainResource(in: resources) else {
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
            let recent = (0..<min(3, assets.count)).map { assets.object(at: $0) }
            albums.append(MediaAlbum(collection: collection, count: assets.count, cover: recent.first, recent: recent))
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
