import Foundation

/// Rules for keeping tags, Trash, covers and album order attached to the right photos.
/// Apple's local ids only work on one device, so each one is linked to its iCloud id.
enum IdentityLinks {
    /// Ids that are in the library now but have no iCloud id saved yet.
    static func needingCloudID(
        referenced: Set<String>, present: Set<String>, links: [String: String], unavailable: Set<String>
    ) -> [String] {
        referenced.filter { present.contains($0) && links[$0] == nil && !unavailable.contains($0) }.sorted()
    }

    /// Saved ids that no longer match anything, with the iCloud id that can find them again.
    static func missing(referenced: Set<String>, present: Set<String>, links: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for id in referenced where !present.contains(id) {
            if let cloudID = links[id] { result[id] = cloudID }
        }
        return result
    }

    /// Renames keys. `merge` decides what to keep when the new key already has a value.
    static func remapKeys<Value>(
        _ values: [String: Value], using map: [String: String], merge: (Value, Value) -> Value
    ) -> [String: Value] {
        var result = values
        for (old, new) in map where old != new {
            guard let moved = result.removeValue(forKey: old) else { continue }
            if let existing = result[new] {
                result[new] = merge(existing, moved)
            } else {
                result[new] = moved
            }
        }
        return result
    }

    /// Renames ids in an ordered list, keeping the order and dropping repeats.
    static func remapList(_ ids: [String], using map: [String: String]) -> [String] {
        var seen = Set<String>()
        return ids.map { map[$0] ?? $0 }.filter { seen.insert($0).inserted }
    }
}
