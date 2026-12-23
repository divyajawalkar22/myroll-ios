/// The last changes that can be taken back, newest last. Android keeps 10 too (`plusUndo`).
struct UndoHistory<Change> {
    private let limit = 10
    private(set) var changes: [Change] = []

    var isEmpty: Bool { changes.isEmpty }

    mutating func add(_ change: Change) {
        changes = Array((changes + [change]).suffix(limit))
    }

    mutating func takeLast() -> Change? { changes.popLast() }
}
