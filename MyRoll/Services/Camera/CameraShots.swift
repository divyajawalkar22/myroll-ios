import AVFoundation
import CoreImage
import ImageIO
import Photos
import UniformTypeIdentifiers

/// Everything needed to finish a photo or video, kept beside its file until Apple Photos has it.
struct ShotRecipe: Codable, Equatable, Sendable {
    let id: UUID
    let isVideo: Bool
    let takenAt: Date
    /// Shape of the saved photo: width divided by height.
    var ratio = 0.75
    /// Frame lines: the share of the picture that is saved.
    var scale = 1.0
    var look = CameraLook()
    /// Kind of file the camera gave: "heic" or "jpg".
    var fileExtension = "heic"
    /// Apple's name for the saved item, written just before saving. It stops a shot from being saved twice.
    var assetID: String?
    /// How often the look couldn't be added.
    var failures = 0

    init(isVideo: Bool, takenAt: Date = Date()) {
        id = UUID()
        self.isVideo = isVideo
        self.takenAt = takenAt
    }

    /// "MyRoll_20261225_184500_123"
    var fileName: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
        return "MyRoll_\(formatter.string(from: takenAt))"
    }
}

/// Shots that aren't in Apple Photos yet, one folder each. They survive a crash and a restart.
struct ShotFolder: Sendable {
    let root: URL

    static let standard = ShotFolder(root: URL.applicationSupportDirectory.appendingPathComponent("CameraShots", isDirectory: true))

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func recipeFile(_ id: UUID) -> URL { folder(id).appendingPathComponent("shot.json") }

    /// The photo as the camera gave it.
    func original(_ recipe: ShotRecipe) -> URL { folder(recipe.id).appendingPathComponent("original").appendingPathExtension(recipe.fileExtension) }
    func video(_ id: UUID) -> URL { folder(id).appendingPathComponent("video.mov") }
    func finished(_ id: UUID, _ type: UTType) -> URL {
        folder(id).appendingPathComponent("finished").appendingPathExtension(type.preferredFilenameExtension ?? "jpg")
    }

    func write(_ recipe: ShotRecipe) throws {
        try FileManager.default.createDirectory(at: folder(recipe.id), withIntermediateDirectories: true)
        try JSONEncoder().encode(recipe).write(to: recipeFile(recipe.id), options: .atomic)
    }

    func recipe(_ id: UUID) -> ShotRecipe? {
        (try? Data(contentsOf: recipeFile(id))).flatMap { try? JSONDecoder().decode(ShotRecipe.self, from: $0) }
    }

    /// Oldest first.
    func waiting() -> [ShotRecipe] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { UUID(uuidString: $0.lastPathComponent) }.compactMap(recipe).sorted { $0.takenAt < $1.takenAt }
    }

    func remove(_ id: UUID) { try? FileManager.default.removeItem(at: folder(id)) }
}

/// Where finished shots go. Tests use their own.
protocol ShotLibrary: Sendable {
    var canSave: Bool { get }
    func contains(_ assetID: String) async -> Bool
    /// Returns Apple's name for the new item. `willSave` gets that name just before it is saved.
    func save(_ file: URL, name: String, recipe: ShotRecipe, willSave: @escaping @Sendable (String) -> Void) async throws -> String
}

enum ShotError: Error { case noAccess, noFile, notSaved }

/// Finishes shots and saves them, one at a time. A shot's files go away only once Apple Photos has it.
actor CameraSaver {
    enum Result: Equatable, Sendable {
        case saved(assetID: String)
        /// Not saved yet. The files are still here and MyRoll tries again later.
        case waiting
        /// Nothing usable was recorded.
        case empty
    }

    static let shared = CameraSaver(folder: .standard, library: ApplePhotosShots())

    private let folder: ShotFolder
    private let library: any ShotLibrary
    /// Being taken or saved right now, so a retry leaves them alone.
    private var busy: Set<UUID> = []
    private var last: Task<Void, Never>?

    init(folder: ShotFolder, library: any ShotLibrary) {
        self.folder = folder
        self.library = library
    }

    /// Puts the camera's photo on disk first, then finishes and saves it.
    func savePhoto(_ data: Data, _ plan: ShotRecipe) async throws -> Result {
        var recipe = plan
        recipe.fileExtension = Self.fileExtension(of: data)
        do {
            try folder.write(recipe)
            try data.write(to: folder.original(recipe), options: .atomic)
        } catch {
            folder.remove(recipe.id)
            throw error
        }
        busy.insert(recipe.id)
        return await finish(recipe.id)
    }

    /// A file to record into.
    func beginVideo(_ recipe: ShotRecipe) throws -> URL {
        try folder.write(recipe)
        busy.insert(recipe.id)
        return folder.video(recipe.id)
    }

    /// Call after the recording is closed.
    func finishVideo(_ id: UUID) async -> Result { await finish(id) }

    /// Tries everything that is still waiting, also from before a crash. Returns what was saved.
    @discardableResult
    func retryWaiting() async -> [String] {
        guard library.canSave else { return [] }
        var saved: [String] = []
        for recipe in folder.waiting() where !busy.contains(recipe.id) {
            busy.insert(recipe.id)
            if case .saved(let assetID) = await finish(recipe.id) { saved.append(assetID) }
        }
        return saved
    }

    var waitingCount: Int { folder.waiting().count }

    private func finish(_ id: UUID) async -> Result {
        let previous = last
        let task = Task { () -> Result in
            await previous?.value
            return await self.work(on: id)
        }
        last = Task { _ = await task.value }
        let result = await task.value
        busy.remove(id)
        return result
    }

    private func work(on id: UUID) async -> Result {
        guard var recipe = folder.recipe(id) else { return .empty }
        // MyRoll may have closed right after Apple Photos took it.
        if let assetID = recipe.assetID, await library.contains(assetID) {
            folder.remove(id)
            return .saved(assetID: assetID)
        }
        let file: URL
        if recipe.isVideo {
            file = folder.video(id)
            guard await Self.isPlayable(file) else {
                folder.remove(id)
                return .empty
            }
        } else {
            guard FileManager.default.fileExists(atPath: folder.original(recipe).path) else {
                folder.remove(id)
                return .empty
            }
            if let developed = try? ShotDeveloper.develop(recipe, in: folder) {
                file = developed
            } else {
                // iOS doesn't let apps draw in the background, so the first failure waits for the next try.
                recipe.failures += 1
                try? folder.write(recipe)
                guard recipe.failures > 1 else { return .waiting }
                // The plain photo is better than none.
                file = folder.original(recipe)
            }
        }
        guard library.canSave else { return .waiting }
        let folder = self.folder, planned = recipe
        do {
            let assetID = try await library.save(file, name: "\(recipe.fileName).\(file.pathExtension)", recipe: recipe) { assetID in
                var marked = planned
                marked.assetID = assetID
                try? folder.write(marked)
            }
            folder.remove(id)
            return .saved(assetID: assetID)
        } catch {
            return .waiting
        }
    }

    private static func fileExtension(of photo: Data) -> String {
        let type = CGImageSourceCreateWithData(photo as CFData, nil).flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) }
        return type?.preferredFilenameExtension ?? "jpg"
    }

    private static func isPlayable(_ file: URL) async -> Bool {
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        let video = AVURLAsset(url: file)
        guard let tracks = try? await video.loadTracks(withMediaType: .video), !tracks.isEmpty,
              let length = try? await video.load(.duration) else { return false }
        return length.seconds > 0
    }
}

/// Turns the camera's photo into the finished one. Android equivalent: `CameraPhotoDeveloper.kt`.
enum ShotDeveloper {
    /// Returns the file to save. A photo that needs no change is saved exactly as the camera made it.
    static func develop(_ recipe: ShotRecipe, in folder: ShotFolder) throws -> URL {
        let original = folder.original(recipe)
        guard let size = uprightSize(of: original) else { throw ShotError.noFile }
        let region = SavedRegion(frameWidth: size.width, frameHeight: size.height, ratio: recipe.ratio, scale: recipe.scale)
        if recipe.look.isPlain, region.isWhole { return original }

        guard let source = PhotoEditRenderer.open(original) else { throw ShotError.noFile }
        var image = CameraRenderer.tone(CameraRenderer.crop(source.image, ratio: recipe.ratio, scale: recipe.scale), recipe.look)
        if let text = recipe.look.stamp { image = CameraRenderer.add(CameraRenderer.stamp(text, in: image.extent.size), to: image) }
        guard let picture = CameraRenderer.context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: source.colorSpace) else {
            throw ShotError.notSaved
        }
        do {
            let file = folder.finished(recipe.id, .heic)
            try PhotoEditRenderer.write(picture, detailsOf: original, to: file, type: .heic)
            return file
        } catch {
            let file = folder.finished(recipe.id, .jpeg)
            try PhotoEditRenderer.write(picture, detailsOf: original, to: file, type: .jpeg)
            return file
        }
    }

    static func uprightSize(of file: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let details = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = details[kCGImagePropertyPixelWidth] as? Int, let height = details[kCGImagePropertyPixelHeight] as? Int else { return nil }
        // Orientations 5 to 8 are stored on their side.
        let isOnSide = (details[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return isOnSide ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }
}

/// Saves to Apple Photos, in the album "MyRoll Camera", without a location.
struct ApplePhotosShots: ShotLibrary {
    static let albumTitle = "MyRoll Camera"

    private final class SavedName: @unchecked Sendable { var value: String? }

    private var access: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }
    var canSave: Bool { access == .authorized || access == .limited }

    func contains(_ assetID: String) async -> Bool {
        await PhotoReader.read { PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).count > 0 }
    }

    func save(_ file: URL, name: String, recipe: ShotRecipe, willSave: @escaping @Sendable (String) -> Void) async throws -> String {
        guard canSave else { throw ShotError.noAccess }
        // With "Selected photos" iOS lets apps add photos, but not albums.
        guard access == .authorized else { return try await add(file, name, recipe, toAlbum: false, willSave) }
        do {
            return try await add(file, name, recipe, toAlbum: true, willSave)
        } catch {
            // The photo matters more than its album.
            return try await add(file, name, recipe, toAlbum: false, willSave)
        }
    }

    private func add(_ file: URL, _ name: String, _ recipe: ShotRecipe, toAlbum: Bool, _ willSave: @escaping @Sendable (String) -> Void) async throws -> String {
        let album = await PhotoReader.read { toAlbum ? Self.findAlbum() : nil }
        let saved = SavedName()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = name
            request.addResource(with: recipe.isVideo ? .video : .photo, fileURL: file, options: options)
            request.creationDate = recipe.takenAt
            guard let item = request.placeholderForCreatedAsset else { return }
            saved.value = item.localIdentifier
            willSave(item.localIdentifier)
            guard toAlbum else { return }
            if let album {
                PHAssetCollectionChangeRequest(for: album)?.addAssets([item] as NSArray)
            } else {
                PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: Self.albumTitle).addAssets([item] as NSArray)
            }
        }
        guard let assetID = saved.value else { throw ShotError.notSaved }
        return assetID
    }

    private static func findAlbum() -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "localizedTitle == %@", albumTitle)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
    }
}

/// Free space on the iPhone. iOS can clear some space by itself, and this counts that too.
enum FreeSpace {
    static let forPhoto: Int64 = 60_000_000
    static let forVideo: Int64 = 250_000_000

    static func has(_ bytes: Int64, free: Int64? = available) -> Bool { free.map { $0 >= bytes } ?? true }

    static var available: Int64? {
        (try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
    }
}
