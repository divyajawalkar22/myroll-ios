import Foundation

/// Everything MyRoll Pro adds. Browsing, Trash, undo, sharing and favorites stay free.
/// Android also sells favorites and the camera. Apple doesn't allow charging for features the phone has itself.
enum ProFeature: String, CaseIterable, Identifiable, Sendable {
    case albums, tags, cleanup, memories, search, editor, locked
    var id: String { rawValue }

    var headline: String {
        switch self {
        case .albums: return "albums are\na Pro thing."
        case .tags: return "tags are\na Pro thing."
        case .cleanup: return "cleanup is\na Pro thing."
        case .memories: return "memories are\na Pro thing."
        case .search: return "search is\na Pro thing."
        case .editor: return "editing is\na Pro thing."
        case .locked: return "locked album is\na Pro thing."
        }
    }

    var line: String {
        switch self {
        case .albums: return "One flick and it’s sorted."
        case .tags: return "Private labels, kept only on this iPhone."
        case .cleanup: return "Old screenshots and copies, found for you."
        case .memories: return "Your photos, back on their day."
        case .search: return "Find anything by name, album or date."
        case .editor: return "Crop, filters, markup, trim."
        case .locked: return "Private photos behind Face ID."
        }
    }

    var icon: String {
        switch self {
        case .albums: return "paperplane"
        case .tags: return "tag"
        case .cleanup: return "sparkles"
        case .memories: return "clock.arrow.circlepath"
        case .search: return "magnifyingglass"
        case .editor: return "pencil"
        case .locked: return "lock"
        }
    }
}
