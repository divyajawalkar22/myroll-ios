import Foundation
import Observation
import Photos

/// An album the user can add shared items to.
struct ShareAlbum: Identifiable {
    let collection: PHAssetCollection
    let count: Int
    /// The newest photo that isn't in MyRoll Trash.
    let cover: PHAsset?

    var id: String { collection.localIdentifier }
    var title: String { collection.localizedTitle ?? "Untitled" }
}

/// Saves shared photos and videos to Apple Photos.
///
/// Albums belong to Pro. Apple doesn't allow purchases or marketing in an extension (rule 4.4), so without Pro
/// it simply saves the items and says nothing about Pro. MyRoll itself offers albums the next time it opens.
@MainActor
@Observable
final class ShareModel {
    enum Phase {
        case loading
        /// Photo access is off.
        case noAccess
        case albums([ShareAlbum])
        /// Without Pro, or when MyRoll can see only selected photos: iOS hides albums then.
        case saveOnly
        case saving(toAlbum: Bool)
        case done(String, hasProblem: Bool)
    }

    private(set) var phase = Phase.loading
    let count: Int

    @ObservationIgnored private let providers: [NSItemProvider]
    @ObservationIgnored private let shared: UserDefaults?

    init(providers: [NSItemProvider], shared: UserDefaults? = AppGroup.defaults) {
        self.providers = providers
        self.shared = shared
        count = providers.count
    }

    private var isPro: Bool { shared?.bool(forKey: AppGroup.Keys.isPro) ?? false }

    func start() async {
        switch await PHPhotoLibrary.requestAuthorization(for: .readWrite) {
        case .authorized:
            guard isPro else {
                phase = .saveOnly
                return
            }
            let order = shared?.stringArray(forKey: AppGroup.Keys.albumOrder) ?? []
            let hidden = AppGroup.trashedIDs(in: shared) ?? []
            phase = .albums(await PhotoReader.read { Self.readAlbums(order: order, hidden: hidden) })
        case .limited: phase = .saveOnly
        default: phase = .noAccess
        }
    }

    // MARK: Saving

    func save(to album: ShareAlbum?) async {
        await save(to: album?.collection, title: album?.title)
    }

    /// Creates the album and adds the items to it.
    func save(toNewAlbum name: String) async {
        phase = .saving(toAlbum: true)
        let created = NewID()
        do {
            try await PHPhotoLibrary.shared().performChanges {
                created.value = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
                    .placeholderForCreatedAssetCollection.localIdentifier
            }
        } catch {
            phase = .done("The album couldn’t be created. Nothing was added.", hasProblem: true)
            return
        }
        let id = created.value ?? ""
        let collection = await PhotoReader.read {
            PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
        }
        guard let collection else {
            phase = .done("The album couldn’t be opened. Nothing was added.", hasProblem: true)
            return
        }
        await save(to: collection, title: name)
    }

    private func save(to collection: PHAssetCollection?, title: String?) async {
        phase = .saving(toAlbum: collection != nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var savedIDs: [String] = []
        var failed = 0
        // One at a time: an extension has little memory, and one bad item shouldn't stop the others.
        for provider in providers {
            do {
                let file = try await SharedFile.load(provider, into: folder)
                savedIDs.append(try await Self.save(file, to: collection))
            } catch {
                failed += 1
            }
        }
        if collection == nil, !isPro { SharedInbox(defaults: shared).add(savedIDs) }
        phase = .done(SharedMedia.result(saved: savedIDs.count, failed: failed, album: title), hasProblem: failed > 0)
    }

    /// Returns the id of the new item.
    private nonisolated static func save(_ file: SharedFile, to collection: PHAssetCollection?) async throws -> String {
        let created = NewID()
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = file.url.lastPathComponent
            options.shouldMoveFile = true
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: file.isVideo ? .video : .photo, fileURL: file.url, options: options)
            guard let item = request.placeholderForCreatedAsset else { return }
            created.value = item.localIdentifier
            if let collection {
                PHAssetCollectionChangeRequest(for: collection)?.addAssets([item] as NSArray)
            }
        }
        guard let id = created.value else { throw SharedFile.Problem.notAvailable }
        return id
    }

    // MARK: Albums

    /// The user's own albums, in the order they have in MyRoll. Only call this inside `PhotoReader.read`.
    private nonisolated static func readAlbums(order: [String], hidden: Set<String>) -> [ShareAlbum] {
        var albums: [ShareAlbum] = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil).enumerateObjects { collection, _, _ in
            guard collection.canPerform(.addContent) else { return }
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let assets = PHAsset.fetchAssets(in: collection, options: options)
            let newest = (0..<min(20, assets.count)).lazy.map { assets.object(at: $0) }
            albums.append(ShareAlbum(collection: collection, count: assets.count, cover: newest.first { !hidden.contains($0.localIdentifier) }))
        }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return albums.enumerated()
            .sorted { a, b in (rank[a.element.id] ?? order.count + a.offset) < (rank[b.element.id] ?? order.count + b.offset) }
            .map { $0.element }
    }
}

/// Holds an id written inside a PhotoKit change block.
private final class NewID: @unchecked Sendable {
    var value: String?
}
