import Foundation

/// What a move really changes. An item can already be in the target album, so undo must
/// only reverse these changes, never remove something the user put there earlier.
struct MovePlan: Equatable {
    /// Ids that were not in the target album yet.
    let added: [String]
    /// Ids taken out of the album the user was viewing.
    let removed: [String]

    /// `sourceIDs` is nil when the move doesn't take items out of an album.
    static func make(itemIDs: [String], destinationIDs: Set<String>, sourceIDs: Set<String>?) -> MovePlan {
        MovePlan(
            added: itemIDs.filter { !destinationIDs.contains($0) },
            removed: itemIDs.filter { sourceIDs?.contains($0) ?? false }
        )
    }
}
