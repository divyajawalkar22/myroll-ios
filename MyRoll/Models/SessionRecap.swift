import Foundation

/// What one visit to Sort got done.
struct SessionRecap: Identifiable, Equatable {
    let id = UUID()
    var seen = 0
    var trashed = 0
    var moved = 0
    /// Space waiting in Trash. Zero when no size is known.
    var trashedBytes: Int64 = 0

    /// Only a real sorting session earns a recap: 5 cleared, or a long look around with a few cleared.
    var isWorthShowing: Bool {
        let cleared = trashed + moved
        return cleared >= 5 || (seen >= 30 && cleared >= 2)
    }
}
