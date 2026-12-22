import Foundation
import Observation

/// Private on-device data that the Photos library doesn't support: tags, album order and covers, avatar.
/// Android equivalent: `LocalMetadataStore` (SQLite). Stored as one small JSON file in Application Support.
@MainActor
@Observable
final class MetadataStore {
    struct TagInfo: Codable, Hashable, Identifiable {
        var name: String
        var pinned: Bool
        var lastUsed: Date
        var id: String { name.lowercased() }
    }

    private struct Snapshot: Codable {
        var tagsByItem: [String: [String]] = [:]
        var tagLibrary: [String: TagInfo] = [:]
        var albumCovers: [String: String] = [:]
        var albumOrder: [String] = []
        var avatarID: String?
    }

    private(set) var tagsByItem: [String: [String]] = [:]
    private(set) var tagLibrary: [String: TagInfo] = [:]
    private(set) var albumCovers: [String: String] = [:]
    private(set) var albumOrder: [String] = []
    private(set) var avatarID: String?

    private let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            self.fileURL = folder.appendingPathComponent("myroll-metadata.json")
        }
        if let data = try? Data(contentsOf: self.fileURL),
           let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            tagsByItem = snapshot.tagsByItem
            tagLibrary = snapshot.tagLibrary
            albumCovers = snapshot.albumCovers
            albumOrder = snapshot.albumOrder
            avatarID = snapshot.avatarID
        }
    }

    private func save() {
        let snapshot = Snapshot(
            tagsByItem: tagsByItem, tagLibrary: tagLibrary, albumCovers: albumCovers,
            albumOrder: albumOrder, avatarID: avatarID
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: Moving to a new iPhone

    /// Every photo and album id saved in this file.
    var referencedIDs: Set<String> {
        var ids = Set(tagsByItem.keys)
        ids.formUnion(albumCovers.keys)
        ids.formUnion(albumCovers.values)
        ids.formUnion(albumOrder)
        if let avatarID { ids.insert(avatarID) }
        return ids
    }

    /// Follows photos and albums whose id changed.
    func remapIDs(_ map: [String: String]) {
        tagsByItem = IdentityLinks.remapKeys(tagsByItem, using: map) { existing, moved in
            Self.normalizeTags(existing + moved)
        }
        albumCovers = IdentityLinks.remapKeys(albumCovers, using: map) { existing, _ in existing }
            .mapValues { map[$0] ?? $0 }
        albumOrder = IdentityLinks.remapList(albumOrder, using: map)
        avatarID = avatarID.map { map[$0] ?? $0 }
        save()
    }

    // MARK: Tags

    /// Trims, limits to 32 characters and removes case-insensitive duplicates (same rules as Android).
    nonisolated static func normalizeTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in tags {
            let trimmed = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
            guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    func tags(for itemID: String) -> [String] { tagsByItem[itemID] ?? [] }

    var taggedItemCount: Int { tagsByItem.values.filter { !$0.isEmpty }.count }

    func setTags(_ tags: [String], for itemID: String) {
        let clean = Self.normalizeTags(tags)
        if clean.isEmpty {
            tagsByItem.removeValue(forKey: itemID)
        } else {
            tagsByItem[itemID] = clean
        }
        let now = Date()
        for tag in clean {
            var info = tagLibrary[tag.lowercased()] ?? TagInfo(name: tag, pinned: false, lastUsed: now)
            info.lastUsed = now
            tagLibrary[tag.lowercased()] = info
        }
        save()
    }

    func togglePin(_ tag: String) {
        var info = tagLibrary[tag.lowercased()] ?? TagInfo(name: tag, pinned: false, lastUsed: Date())
        info.pinned.toggle()
        tagLibrary[tag.lowercased()] = info
        save()
    }

    /// Pinned first, then most recently used, then by name.
    var tagSuggestions: [TagInfo] {
        tagLibrary.values.sorted {
            if $0.pinned != $1.pinned { return $0.pinned }
            if $0.lastUsed != $1.lastUsed { return $0.lastUsed > $1.lastUsed }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Item ids with a tag containing `query` (case-insensitive).
    func itemIDs(withTagMatching query: String) -> Set<String> {
        var ids = Set<String>()
        for (id, tags) in tagsByItem where tags.contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
            ids.insert(id)
        }
        return ids
    }

    func setAvatar(_ assetID: String?) {
        avatarID = assetID
        save()
    }

    // MARK: Albums

    func coverID(for albumID: String) -> String? { albumCovers[albumID] }

    func setCover(_ assetID: String?, for albumID: String) {
        albumCovers[albumID] = assetID
        save()
    }

    /// Applies the user's custom order; albums not in the saved order keep their Photos order at the end.
    func ordered(_ albums: [MediaAlbum]) -> [MediaAlbum] {
        let rank = Dictionary(albumOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return albums.enumerated().sorted { a, b in
            let ra = rank[a.element.id] ?? (albumOrder.count + a.offset)
            let rb = rank[b.element.id] ?? (albumOrder.count + b.offset)
            return ra < rb
        }.map(\.element)
    }

    /// Moves `draggedID` to the position of `targetID`.
    func moveAlbum(_ draggedID: String, to targetID: String, in albums: [MediaAlbum]) {
        var ids = ordered(albums).map(\.id)
        guard draggedID != targetID, let from = ids.firstIndex(of: draggedID), let to = ids.firstIndex(of: targetID) else { return }
        ids.remove(at: from)
        ids.insert(draggedID, at: to)
        albumOrder = ids
        save()
    }
}
