import Foundation
import UniformTypeIdentifiers

/// Rules and words for photos and videos shared from other apps. Android equivalent: `SharedImportSheet`.
enum SharedMedia {
    struct Kind: Equatable {
        /// The type to ask the other app for.
        let type: String
        let isVideo: Bool
    }

    /// The other app lists its best version first. Nil when it offers no photo or video.
    static func kind(of types: [String]) -> Kind? {
        for identifier in types {
            guard let type = UTType(identifier) else { continue }
            if type.conforms(to: .image) { return Kind(type: identifier, isVideo: false) }
            if type.conforms(to: .movie) { return Kind(type: identifier, isVideo: true) }
        }
        return nil
    }

    static func intro(count: Int, toAlbum: Bool) -> String {
        let how = toAlbum ? "added as" : "saved as"
        return count == 1 ? "The shared item will be \(how) a copy." : "\(count) shared items will be \(how) copies."
    }

    /// `album` is nil when the items were only saved to Photos.
    static func result(saved: Int, failed: Int, album: String?) -> String {
        let done = album.map { "Added \(items(saved)) to \($0)" } ?? "Saved \(items(saved)) to Photos"
        if failed == 0 { return "\(done)." }
        let problem = "\(items(failed)) couldn’t be \(album == nil ? "saved" : "added")."
        return saved == 0 ? "\(problem) Nothing was changed in the app you shared from." : "\(done). \(problem)"
    }

    private static func items(_ count: Int) -> String { count == 1 ? "1 item" : "\(count) items" }
}

/// Rules for naming a new album.
enum AlbumName {
    struct Problem: LocalizedError {
        let errorDescription: String?
    }

    /// The name to use, or why it can't be used.
    static func check(_ text: String, existing: [String]) -> Result<String, Problem> {
        let clean = text.replacingOccurrences(of: "/", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let name = String(clean.prefix(48))
        if name.isEmpty { return .failure(Problem(errorDescription: "Enter an album name.")) }
        if existing.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            return .failure(Problem(errorDescription: "An album with that name already exists."))
        }
        return .success(name)
    }
}

/// Items the Share Extension saved for someone without Pro. MyRoll offers to put them in an album the next time it opens.
struct SharedInbox {
    let defaults: UserDefaults?

    var ids: [String] { defaults?.stringArray(forKey: AppGroup.Keys.savedWithoutAlbum) ?? [] }

    func add(_ new: [String]) {
        guard !new.isEmpty else { return }
        defaults?.set(ids + new, forKey: AppGroup.Keys.savedWithoutAlbum)
    }

    /// Leaves items that were shared in the meantime.
    func remove(_ done: [String]) { defaults?.set(ids.filter { !done.contains($0) }, forKey: AppGroup.Keys.savedWithoutAlbum) }
}
