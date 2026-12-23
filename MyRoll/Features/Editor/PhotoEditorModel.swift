import Observation
import Photos
import SwiftUI

/// Holds a photo while it is edited, and keeps its preview up to date.
@MainActor
@Observable
final class PhotoEditorModel {
    struct Preview {
        let image: CGImage
        /// The edit this picture shows.
        let edit: PhotoEdit
        let includesCrop: Bool
        let number: Int
    }

    let item: MediaItem
    private(set) var history = EditHistory()
    private(set) var original: CGImage?
    private(set) var preview: Preview?
    private(set) var enhancement: AutoEnhance?
    private(set) var filterPictures: [PhotoFilter: CGImage] = [:]
    private(set) var isSaving = false
    var errorMessage: String?
    /// The Crop tab shows the whole photo, with the crop as a frame over it.
    var showsWholePhoto = false { didSet { render() } }

    @ObservationIgnored private var input: PHContentEditingInput?
    @ObservationIgnored private var source: PhotoEditRenderer.Source?
    @ObservationIgnored private var isRendering = false
    @ObservationIgnored private var needsRender = false

    init(item: MediaItem) { self.item = item }

    var edit: PhotoEdit { history.edit }
    /// Pixels of the preview's original.
    var sourceSize: CGSize { source?.size ?? .zero }

    func open() async {
        guard input == nil else { return }
        do {
            let input = try await EditSaver.open(item.asset)
            guard let url = input.fullSizeImageURL else { throw EditError.cannotOpen }
            let source = await Task.detached(priority: .userInitiated) { PhotoEditRenderer.open(url, longestSide: 1600) }.value
            guard let source else { throw EditError.cannotOpen }
            self.input = input
            self.source = source
            original = await Task.detached(priority: .userInitiated) { PhotoEditRenderer.render(source, PhotoEdit()) }.value
            render()
            let extras = await Task.detached(priority: .userInitiated) {
                (PhotoEditRenderer.enhancement(for: source), PhotoEditRenderer.filterPictures(for: source))
            }.value
            enhancement = extras.0
            filterPictures = extras.1
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Changing

    func update(_ change: (inout PhotoEdit) -> Void) {
        var next = edit
        change(&next)
        history.update(next)
        render()
    }

    /// While a finger is still moving.
    func preview(_ change: (inout PhotoEdit) -> Void) {
        var next = edit
        change(&next)
        history.preview(next)
        render()
    }

    func endGesture() {
        history.endGesture()
        render()
    }

    func undo() {
        history.undo()
        render()
    }

    func reset() { update { $0 = PhotoEdit() } }

    // MARK: Preview

    /// Draws one picture at a time. Changes made meanwhile are drawn together in the next one.
    private func render() {
        needsRender = true
        guard !isRendering, let source else { return }
        isRendering = true
        Task {
            while needsRender {
                needsRender = false
                var wanted = edit
                let includesCrop = !showsWholePhoto
                if !includesCrop { wanted.crop = nil }
                if let preview, preview.edit == wanted, preview.includesCrop == includesCrop { continue }
                let current = wanted
                let image = await Task.detached(priority: .userInitiated) {
                    PhotoEditRenderer.render(source, current, includesCrop: includesCrop)
                }.value
                if let image {
                    preview = Preview(image: image, edit: current, includesCrop: includesCrop, number: (preview?.number ?? 0) + 1)
                } else {
                    errorMessage = "The preview couldn't update."
                }
            }
            isRendering = false
        }
    }

    // MARK: Saving

    /// True when the edit is in the library.
    func save(_ mode: EditSaveMode, album: MediaAlbum?) async -> Bool {
        history.endGesture()
        guard let input, history.hasChanges, !isSaving else { return false }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            try await EditSaver.savePhoto(edit, of: item, input: input, mode: mode, album: album)
            return true
        } catch is CancellationError {
            return false
        } catch {
            errorMessage = (error as? EditError)?.errorDescription ?? "Your edit couldn't be saved. The original is unchanged. \(error.localizedDescription)"
            return false
        }
    }
}
