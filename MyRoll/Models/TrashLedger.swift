import Foundation

/// MyRoll Trash: which items are hidden, and when they were trashed. Saved on every change.
///
/// An entry is removed only when the user restores the item or MyRoll deletes it. A photo that
/// can't be found is never a reason to forget it: access may be limited to selected photos, or
/// iCloud Photos may still be downloading on a new iPhone.
struct TrashLedger {
    private static let key = "myroll.trash.v1"

    /// Asset id -> date trashed.
    private(set) var entries: [String: Date]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        entries = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([String: Date].self, from: $0) } ?? [:]
    }

    func contains(_ id: String) -> Bool { entries[id] != nil }

    func date(of id: String) -> Date? { entries[id] }

    mutating func add(_ ids: [String], at date: Date = Date()) {
        for id in ids { entries[id] = date }
        save()
    }

    mutating func remove(_ ids: [String]) {
        for id in ids { entries.removeValue(forKey: id) }
        save()
    }

    /// Follows items whose id changed, for example after moving to a new iPhone.
    mutating func remap(_ map: [String: String]) {
        entries = IdentityLinks.remapKeys(entries, using: map) { existing, moved in max(existing, moved) }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
