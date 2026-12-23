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
    private(set) var stamp: Stamp?

    @ObservationIgnored private var recap = SessionRecap()
    @ObservationIgnored private var trashedItems: [String: MediaItem] = [:]

    var canUndo: Bool { !history.isEmpty && !isChanging }

    func trash(_ item: MediaItem, in library: PhotoLibrary) {
        library.moveToTrash([item])
        history.add(.trash(item))
        recap.seen += 1
        trashedItems[item.id] = item
        show("Trashed")
        // Ready by the time the recap needs it.
        Task { _ = await library.sizes.load(item) }
    }

    func show(_ word: String) { stamp = Stamp(text: word) }

    /// The user swiped on to another item.
    func countSeen() { recap.seen += 1 }

    /// What this visit got done, or nil when it was too short to mention. Then a new visit starts.
    func takeRecap(in library: PhotoLibrary) -> SessionRecap? {
        var done = recap
        done.trashed = trashedItems.count
        done.trashedBytes = trashedItems.values.reduce(0) { $0 + (library.sizes.bytes(of: $1) ?? 0) }
        recap = SessionRecap()
        trashedItems = [:]
        return done.isWorthShowing ? done : nil
    }

    func move(_ item: MediaItem, from source: MediaAlbum?, to album: MediaAlbum, in library: PhotoLibrary) async throws {
        isChanging = true
        defer { isChanging = false }
        let record = try await library.move([item], from: source, to: album)
        guard !record.added.isEmpty || !record.removed.isEmpty else {
            show("Already in \(album.title)")
            return
        }
        history.add(.move(item, record))
        recap.seen += 1
        recap.moved += 1
        show("Moved")
    }

    /// Takes back the last change. `bringBack` gets the item, to bring it back on screen.
    func undo(in library: PhotoLibrary, bringBack: (MediaItem) -> Void) async throws {
        guard !isChanging else { return }
        while let change = history.takeLast() {
            switch change {
            case .trash(let item):
                // It may have been restored or deleted on the Trash screen meanwhile.
                guard library.isTrashed(item.id) else { continue }
                // One animation, so the photo slides back in.
                withAnimation(.easeOut(duration: 0.25)) {
                    library.restore([item])
                    bringBack(item)
                }
                trashedItems[item.id] = nil
                show("Restored")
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
                bringBack(item)
                recap.moved = max(0, recap.moved - 1)
                show("Moved back")
                return
            }
        }
    }
}
