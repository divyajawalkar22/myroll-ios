import Foundation
import Photos

/// Saves the iCloud id of every photo and album MyRoll remembers something about, and uses it to
/// find them again on a new iPhone. Only items in iCloud Photos have an iCloud id.
@MainActor
final class IdentityKeeper {
    /// Local id -> iCloud id.
    private var links: [String: String]
    /// Items without an iCloud id. Asked once per launch, because lookups are slow.
    private var unavailable = Set<String>()
    private var lastSearch: Date?
    private var isRunning = false
    private let fileURL: URL

    /// iCloud Photos can take hours to download on a new iPhone, so missing items are searched for again.
    private static let searchInterval: TimeInterval = 10 * 60

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("myroll-cloud-ids.json")
        links = (try? Data(contentsOf: fileURL))
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    /// Needs full access: with selected photos only, a hidden photo looks the same as a missing one.
    func sync(library: PhotoLibrary, metadata: MetadataStore) async {
        guard library.access == .full, library.hasLoaded, !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        let referenced = library.referencedIDs.union(metadata.referencedIDs)
        let present = library.presentIDs
        let before = links

        let missing = IdentityLinks.missing(referenced: referenced, present: present, links: links)
        let isDue = lastSearch.map { Date().timeIntervalSince($0) > Self.searchInterval } ?? true
        if !missing.isEmpty, isDue {
            lastSearch = Date()
            let found = await Self.findLocalIDs(for: missing)
            if !found.isEmpty {
                library.remapIDs(found)
                metadata.remapIDs(found)
                links = IdentityLinks.remapKeys(links, using: found) { existing, _ in existing }
            }
        }

        let unlinked = IdentityLinks.needingCloudID(
            referenced: referenced, present: present, links: links, unavailable: unavailable
        )
        if !unlinked.isEmpty {
            let cloudIDs = await Self.findCloudIDs(for: unlinked)
            links.merge(cloudIDs) { _, new in new }
            unavailable.formUnion(unlinked.filter { cloudIDs[$0] == nil })
        }

        if links != before, let data = try? JSONEncoder().encode(links) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private nonisolated static func findCloudIDs(for localIDs: [String]) async -> [String: String] {
        await Task.detached(priority: .utility) {
            var result: [String: String] = [:]
            for (localID, mapping) in PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: localIDs) {
                if case .success(let cloudID) = mapping { result[localID] = cloudID.stringValue }
            }
            return result
        }.value
    }

    /// Old local id -> the local id the same item has on this iPhone.
    private nonisolated static func findLocalIDs(for missing: [String: String]) async -> [String: String] {
        await Task.detached(priority: .utility) {
            var oldIDs: [String: String] = [:]
            for (oldID, cloudID) in missing { oldIDs[cloudID] = oldID }
            let cloudIDs = oldIDs.keys.map { PHCloudIdentifier(stringValue: $0) }
            var result: [String: String] = [:]
            for (cloudID, mapping) in PHPhotoLibrary.shared().localIdentifierMappings(for: cloudIDs) {
                if case .success(let newID) = mapping, let oldID = oldIDs[cloudID.stringValue], oldID != newID {
                    result[oldID] = newID
                }
            }
            return result
        }.value
    }
}
