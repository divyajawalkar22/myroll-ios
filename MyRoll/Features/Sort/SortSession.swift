import Observation
import SwiftUI

/// What the user did while sorting, and how to take it back. The Sort tab has one; every viewer opened
/// from another tab has its own. Android equivalent: the actions in `SortViewModel`.
@MainActor
@Observable
final class SortSession {
    private enum Change {
        case trash(MediaItem)
        case move(MediaItem, MoveRecord)
    }

    private var history = UndoHistory<Change>()
    /// A move, or undoing one, is still being saved.
    private(set) var isChanging = false

    var canUndo: Bool { !history.isEmpty && !isChanging }

    func trash(_ item: MediaItem, in library: PhotoLibrary) {
        library.moveToTrash([item])
        history.add(.trash(item))
    }

    /// False when the item was already in the album, so nothing changed.
    func move(_ item: MediaItem, from source: MediaAlbum?, to album: MediaAlbum, in library: PhotoLibrary) async throws -> Bool {
        isChanging = true
        defer { isChanging = false }
        let record = try await library.move([item], from: source, to: album)
        guard !record.added.isEmpty || !record.removed.isEmpty else { return false }
        history.add(.move(item, record))
        return true
    }

    /// Takes back the last change. `show` gets the item, to bring it back on screen.
    func undo(in library: PhotoLibrary, show: (MediaItem) -> Void) async throws {
        guard !isChanging else { return }
        while let change = history.takeLast() {
            switch change {
            case .trash(let item):
                // It may have been restored or deleted on the Trash screen meanwhile.
                guard library.isTrashed(item.id) else { continue }
                // One animation, so the photo slides back in.
                withAnimation(.easeOut(duration: 0.25)) {
                    library.restore([item])
                    show(item)
                }
                return
            case .move(let item, let record):
                guard library.itemsByID[item.id] != nil else { continue }
                isChanging = true
                defer { isChanging = false }
                do {
                    try await library.undoMove(record)
                } catch {
                    history.add(change)
                    throw error
                }
                show(item)
                return
            }
        }
    }
}
