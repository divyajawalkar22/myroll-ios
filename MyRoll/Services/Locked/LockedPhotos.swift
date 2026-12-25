import CoreLocation
import Foundation
import Photos

/// Locked's connection to the real Photos library.
struct LockedPhotos: LockedLibrary {
    private static var canRead: Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .authorized || status == .limited
    }

    /// Hidden photos and the other shots of a burst count as existing.
    private static func asset(_ id: String) -> PHAsset? {
        guard canRead else { return nil }
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = true
        return PHAsset.fetchAssets(withLocalIdentifiers: [id], options: options).firstObject
    }

    private static func isAlbum(_ collection: PHAssetCollection) -> Bool {
        collection.assetCollectionSubtype != .albumCloudShared && collection.canPerform(.addContent)
    }

    // MARK: Reading

    func original(_ id: String) async throws -> LockedDetails {
        let found: Result<LockedDetails, LockedError> = await PhotoReader.read {
            guard Self.canRead else { return .failure(.noAccess) }
            guard let asset = Self.asset(id) else { return .failure(.cannotRead) }
            guard asset.canPerform(.delete), !asset.sourceType.contains(.typeCloudShared) else { return .failure(.notAllowed) }
            // Deleting one shot of a burst takes the others with it.
            if let burst = asset.burstIdentifier {
                let all = PHFetchOptions()
                all.includeAllBurstAssets = true
                all.includeHiddenAssets = true
                guard PHAsset.fetchAssets(withBurstIdentifier: burst, options: all).count == 1 else { return .failure(.burst) }
            }
            var details = LockedDetails(
                created: asset.creationDate, modified: asset.modificationDate, isFavorite: asset.isFavorite,
                isVideo: asset.mediaType == .video, duration: asset.duration, width: asset.pixelWidth, height: asset.pixelHeight
            )
            if let place = asset.location, CLLocationCoordinate2DIsValid(place.coordinate) {
                func number(_ value: Double, or other: Double) -> Double { value.isFinite ? value : other }
                details.place = LockedPlace(
                    latitude: place.coordinate.latitude, longitude: place.coordinate.longitude, altitude: number(place.altitude, or: 0),
                    horizontalAccuracy: number(place.horizontalAccuracy, or: 0), verticalAccuracy: number(place.verticalAccuracy, or: -1), time: place.timestamp
                )
            }
            PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil).enumerateObjects { album, _, _ in
                if Self.isAlbum(album) { details.albums.append(LockedAlbum(id: album.localIdentifier, title: album.localizedTitle ?? "")) }
            }
            details.parts = PHAssetResource.assetResources(for: asset).map {
                LockedPart(type: $0.type.rawValue, name: $0.originalFilename, uti: $0.uniformTypeIdentifier)
            }
            return .success(details)
        }
        return try found.get()
    }

    func isUnchanged(_ id: String, since details: LockedDetails) async -> Bool {
        await PhotoReader.read {
            guard let asset = Self.asset(id) else { return false }
            return asset.modificationDate == details.modified && asset.isFavorite == details.isFavorite
                && PHAssetResource.assetResources(for: asset).map(\.type.rawValue).sorted() == details.parts.map(\.type).sorted()
        }
    }

    func types(of id: String) async -> [Int]? {
        await PhotoReader.read { Self.asset(id).map { asset in PHAssetResource.assetResources(for: asset).map(\.type.rawValue) } }
    }

    func presence(of id: String) async -> LockedPresence {
        await PhotoReader.read {
            if Self.asset(id) != nil { return .present }
            return PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized ? .absent : .unknown
        }
    }

    func read(_ type: Int, of id: String, into sink: @escaping (Data) throws -> Void) async throws {
        let resource: PHAssetResource? = await PhotoReader.read {
            Self.asset(id).flatMap { asset in PHAssetResource.assetResources(for: asset).first { $0.type.rawValue == type } }
        }
        guard let resource else { throw LockedError.cannotRead }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        let reading = Reading(sink: sink)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                guard reading.begin(continuation) else { return }
                let request = PHAssetResourceManager.default().requestData(
                    for: resource, options: options,
                    dataReceivedHandler: { reading.receive($0) },
                    completionHandler: { reading.finish($0) }
                )
                reading.setRequest(request)
            }
        } onCancel: {
            reading.finish(CancellationError())
        }
    }

    /// One download. It ends once: when Photos is done, when saving fails or when the user cancels.
    /// Apple doesn't promise an answer after cancelling, so this never waits for one.
    private final class Reading: @unchecked Sendable {
        private let lock = NSLock()
        private let sink: (Data) throws -> Void
        private var continuation: CheckedContinuation<Void, Error>?
        private var request: PHAssetResourceDataRequestID?
        private var isDone = false
        private var stoppedEarly = false

        init(sink: @escaping (Data) throws -> Void) { self.sink = sink }

        /// False when it was cancelled before it started.
        func begin(_ continuation: CheckedContinuation<Void, Error>) -> Bool {
            lock.lock()
            let isCancelled = isDone
            if !isCancelled { self.continuation = continuation }
            lock.unlock()
            if isCancelled { continuation.resume(throwing: CancellationError()) }
            return !isCancelled
        }

        func setRequest(_ id: PHAssetResourceDataRequestID) {
            lock.lock()
            request = id
            let stop = stoppedEarly
            lock.unlock()
            if stop { PHAssetResourceManager.default().cancelDataRequest(id) }
        }

        func receive(_ data: Data) {
            lock.lock()
            var failure: Error?
            if !isDone {
                do { try sink(data) } catch { failure = error }
            }
            lock.unlock()
            if let failure { finish(failure) }
        }

        func finish(_ error: Error?) {
            lock.lock()
            guard !isDone else { return lock.unlock() }
            isDone = true
            stoppedEarly = error != nil
            let waiting = continuation, running = request
            continuation = nil
            lock.unlock()
            if error != nil, let running { PHAssetResourceManager.default().cancelDataRequest(running) }
            if let error { waiting?.resume(throwing: error) } else { waiting?.resume() }
        }
    }

    // MARK: Changing

    func delete(_ ids: [String]) async -> LockedDeleteAnswer {
        let assets = await PhotoReader.read { ids.compactMap { Self.asset($0) } }
        guard !assets.isEmpty, assets.count == ids.count else { return .unclear }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets as NSArray) }
            return .deleted
        } catch let error as PHPhotosError where error.code == .userCancelled {
            return .refused
        } catch {
            return .unclear
        }
    }

    func supports(_ types: [Int]) -> Bool {
        PHAssetCreationRequest.supportsAssetResourceTypes(types.map { NSNumber(value: $0) })
    }

    func create(_ files: [LockedOutgoing], details: LockedDetails, onID: @escaping @Sendable (String) -> Void) async throws -> String {
        guard Self.canRead else { throw LockedError.noAccess }
        let albums = await PhotoReader.read { Self.albums(for: details.albums) }
        do {
            return try await Self.add(files, details: details, to: albums, onID: onID)
        } catch {
            guard !albums.isEmpty else { throw error }
            // An album that can't take it must not keep the photo locked.
            return try await Self.add(files, details: details, to: [], onID: onID)
        }
    }

    /// By id, or by name on a new iPhone, where every id is different. An album that is gone is skipped.
    private static func albums(for wanted: [LockedAlbum]) -> [PHAssetCollection] {
        guard !wanted.isEmpty else { return [] }
        var existing: [PHAssetCollection] = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil).enumerateObjects { album, _, _ in
            if isAlbum(album) { existing.append(album) }
        }
        return wanted.compactMap { album in
            existing.first { $0.localIdentifier == album.id } ?? existing.first { !album.title.isEmpty && $0.localizedTitle == album.title }
        }
    }

    private static func add(
        _ files: [LockedOutgoing], details: LockedDetails, to albums: [PHAssetCollection], onID: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let created = CreatedID()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            for file in files {
                guard let type = PHAssetResourceType(rawValue: file.type) else { continue }
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = file.name
                options.uniformTypeIdentifier = file.uti
                request.addResource(with: type, fileURL: file.url, options: options)
            }
            request.creationDate = details.created
            request.isFavorite = details.isFavorite
            if let place = details.place {
                request.location = CLLocation(
                    coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), altitude: place.altitude,
                    horizontalAccuracy: place.horizontalAccuracy, verticalAccuracy: place.verticalAccuracy, timestamp: place.time
                )
            }
            guard let asset = request.placeholderForCreatedAsset else { return }
            created.value = asset.localIdentifier
            onID(asset.localIdentifier)
            for album in albums { PHAssetCollectionChangeRequest(for: album)?.addAssets([asset] as NSArray) }
        }
        guard let id = created.value else { throw LockedError.notRestored }
        return id
    }

    private final class CreatedID: @unchecked Sendable {
        var value: String?
    }
}
