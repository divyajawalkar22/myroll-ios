import AVFoundation
import Photos
import UniformTypeIdentifiers

enum EditSaveMode {
    case replace, copy
}

/// Opens photos and videos for editing, and puts the result in Apple Photos.
/// Replacing keeps the original: Apple Photos can bring it back with Revert.
enum EditSaver {
    /// The photo or video as it looks now, downloaded from iCloud when needed.
    static func open(_ asset: PHAsset) async throws -> PHContentEditingInput {
        let options = PHContentEditingInputRequestOptions()
        options.isNetworkAccessAllowed = true
        // Start from the picture people see, with the edits of other apps already in it.
        options.canHandleAdjustmentData = { _ in false }
        let input: PHContentEditingInput? = await withCheckedContinuation { continuation in
            asset.requestContentEditingInput(with: options) { input, _ in continuation.resume(returning: input) }
        }
        guard let input, input.fullSizeImageURL != nil || input.audiovisualAsset != nil else { throw EditError.cannotOpen }
        return input
    }

    /// iOS lets apps change this item. Items in shared albums can only be copied.
    static func canReplace(_ item: MediaItem) -> Bool {
        // Editing the still would throw away the moving part.
        !item.isLivePhoto && item.asset.canPerform(.content)
    }

    static func temporaryFile(_ fileExtension: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("edits", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)
    }

    /// Saves a finished file. Throws `CancellationError` when the user says no to iOS's question.
    static func save(_ file: URL, of item: MediaItem, input: PHContentEditingInput, mode: EditSaveMode, album: MediaAlbum?) async throws {
        do {
            switch mode {
            case .replace: try await replace(item.asset, with: file, input: input)
            case .copy: try await addCopy(file, of: item, album: album)
            }
        } catch let error as PHPhotosError where error.code == .userCancelled {
            throw CancellationError()
        }
    }

    private static func replace(_ asset: PHAsset, with file: URL, input: PHContentEditingInput) async throws {
        let output = PHContentEditingOutput(contentEditingInput: input)
        // Tells Apple Photos who made the edit, so it can offer Revert.
        output.adjustmentData = PHAdjustmentData(formatIdentifier: "com.myroll.gallery.edit", formatVersion: "1", data: Data("MyRoll".utf8))
        let target = output.renderedContentURL
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.copyItem(at: file, to: target)
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest(for: asset).contentEditingOutput = output
        }
    }

    /// Keeps the date and place, so the copy sits beside the original.
    private static func addCopy(_ file: URL, of item: MediaItem, album: MediaAlbum?) async throws {
        let asset = item.asset
        let name = await PhotoReader.read { PhotoReader.fileName(of: asset) }
        let base = (name as NSString).deletingPathExtension
        let collection = album?.isEditable == true ? album?.collection : nil
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = "\(copyName(base)).\(file.pathExtension)"
            request.addResource(with: asset.mediaType == .video ? .video : .photo, fileURL: file, options: options)
            request.creationDate = asset.creationDate
            request.location = asset.location
            if let collection, let copy = request.placeholderForCreatedAsset {
                PHAssetCollectionChangeRequest(for: collection)?.addAssets([copy] as NSArray)
            }
        }
    }

    /// "IMG_1 (edited)". A copy of a copy keeps the same name.
    static func copyName(_ base: String) -> String {
        if base.isEmpty { return "MyRoll (edited)" }
        return base.contains("(edited)") ? base : "\(base) (edited)"
    }

    // MARK: Photos

    static func savePhoto(_ edit: PhotoEdit, of item: MediaItem, input: PHContentEditingInput, mode: EditSaveMode, album: MediaAlbum?) async throws {
        guard let original = input.fullSizeImageURL else { throw EditError.cannotOpen }
        // Apple takes a replaced photo as JPEG. A copy of a PNG stays a PNG.
        let isPNG = mode == .copy && input.uniformTypeIdentifier == UTType.png.identifier
        let file = try temporaryFile(isPNG ? "png" : "jpg")
        defer { try? FileManager.default.removeItem(at: file) }
        try await Task.detached(priority: .userInitiated) {
            try PhotoEditRenderer.write(edit, of: original, to: file, type: isPNG ? .png : .jpeg)
        }.value
        try await save(file, of: item, input: input, mode: mode, album: album)
    }

    // MARK: Videos

    static func saveVideo(
        _ edit: VideoEdit, of item: MediaItem, input: PHContentEditingInput, mode: EditSaveMode, album: MediaAlbum?,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws {
        guard let video = input.audiovisualAsset else { throw EditError.cannotOpen }
        let file = try temporaryFile("mov")
        defer { try? FileManager.default.removeItem(at: file) }
        try await export(video, edit, to: file, onProgress: onProgress)
        try Task.checkCancellation()
        try await save(file, of: item, input: input, mode: mode, album: album)
    }

    /// Copies the pictures and sound without making them again, so nothing gets worse.
    /// Only when a video can't be copied that way is it made again in the best quality.
    static func export(_ video: AVAsset, _ edit: VideoEdit, to file: URL, onProgress: @escaping @MainActor (Double) -> Void = { _ in }) async throws {
        let composition = try await compose(video, edit)
        let metadata = (try? await video.load(.metadata)) ?? []
        // Slow motion only exists while playing, so it has to be made again.
        let presets = video is AVURLAsset ? [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality] : [AVAssetExportPresetHighestQuality]
        for preset in presets {
            try? FileManager.default.removeItem(at: file)
            guard let session = AVAssetExportSession(asset: composition, presetName: preset) else { continue }
            session.outputURL = file
            session.outputFileType = .mov
            session.metadata = metadata
            let progress = Task { @MainActor in
                while !Task.isCancelled {
                    onProgress(Double(session.progress))
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
            await withTaskCancellationHandler { await session.export() } onCancel: { session.cancelExport() }
            progress.cancel()
            try Task.checkCancellation()
            if session.status == .completed, await isPlayable(file) { return }
        }
        throw EditError.videoFailed
    }

    private static func compose(_ video: AVAsset, _ edit: VideoEdit) async throws -> AVMutableComposition {
        let length = try await video.load(.duration)
        let start = CMTimeMultiplyByFloat64(length, multiplier: edit.start), end = CMTimeMultiplyByFloat64(length, multiplier: edit.end)
        let range = CMTimeRange(start: start, end: end)
        let composition = AVMutableComposition()
        guard let track = try await video.loadTracks(withMediaType: .video).first,
              let target = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw EditError.videoFailed
        }
        try await insert(track, range, into: target)
        let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
        target.preferredTransform = edit.quarterTurns == 0 ? transform
            : VideoEdit.rotated(transform, size: size, quarterTurns: edit.quarterTurns)
        if !edit.isMuted {
            for sound in try await video.loadTracks(withMediaType: .audio) {
                guard let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                try await insert(sound, range, into: target)
            }
        }
        return composition
    }

    /// Sound can start later or end sooner than the picture.
    private static func insert(_ track: AVAssetTrack, _ range: CMTimeRange, into target: AVMutableCompositionTrack) async throws {
        let part = range.intersection(try await track.load(.timeRange))
        guard !part.isEmpty else { return }
        try target.insertTimeRange(part, of: track, at: CMTimeSubtract(part.start, range.start))
    }

    private static func isPlayable(_ file: URL) async -> Bool {
        let result = AVURLAsset(url: file)
        guard let tracks = try? await result.loadTracks(withMediaType: .video), !tracks.isEmpty,
              let length = try? await result.load(.duration) else { return false }
        return length.seconds > 0
    }
}
