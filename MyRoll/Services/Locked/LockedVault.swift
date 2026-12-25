import CryptoKit
import Foundation

/// A file on its way back to Photos.
struct LockedOutgoing: Sendable {
    let type: Int
    let name: String
    let uti: String
    let url: URL
}

/// What Locked needs from the Photos library. The tests use a pretend one.
protocol LockedLibrary: Sendable {
    /// Everything about an item. Throws when it can't be locked safely.
    func original(_ id: String) async throws -> LockedDetails
    func isUnchanged(_ id: String, since details: LockedDetails) async -> Bool
    /// Reads one file of an item, piece by piece, downloading it from iCloud when needed.
    func read(_ type: Int, of id: String, into sink: @escaping (Data) throws -> Void) async throws
    /// The kinds of files an item has. Nil when the item isn't in Photos.
    func types(of id: String) async -> [Int]?
    func presence(of id: String) async -> LockedPresence
    /// Asks iOS, which asks the user.
    func delete(_ ids: [String]) async -> LockedDeleteAnswer
    func supports(_ types: [Int]) -> Bool
    /// Adds one item. `onID` runs with its id just before Photos saves it.
    func create(_ files: [LockedOutgoing], details: LockedDetails, onID: @escaping @Sendable (String) -> Void) async throws -> String
}

struct LockedItem: Identifiable, Equatable, Sendable {
    let id: String
    let lockedAt: Date
    let details: LockedDetails

    var isVideo: Bool { details.isVideo }
    var mainPart: LockedPart? {
        RestorePlan.main(details.parts.map(\.type), isVideo: isVideo).flatMap { type in details.parts.first { $0.type == type } }
    }
}

struct LockedContents: Equatable, Sendable {
    /// Newest first.
    var items: [LockedItem] = []
    /// Kept, but their key isn't on this iPhone.
    var withoutKey = 0
    /// Kept, but their note can't be read.
    var damaged = 0
    /// The Keychain didn't answer. Trying again can help.
    var keyUnavailable = false

    var isEmpty: Bool { items.isEmpty && withoutKey == 0 && damaged == 0 && !keyUnavailable }
}

/// Items that are out of Locked again, and the MyRoll tags they had.
struct LockedReturned: Equatable, Sendable {
    let assetIDs: [String]
    let tags: [String]
}

struct LockOutcome: Sendable {
    /// Ids of originals that are now only in Locked.
    var locked: [String] = []
    var errors: [LockedError] = []
    var refused = false
    /// Both copies were kept, because iOS gave no clear answer.
    var unclear = 0
    var cancelled = false
}

struct LockedLeftovers: Equatable, Sendable {
    /// Originals that turned out to be gone, so their items are now in Locked.
    var locked: [String] = []
    var returned: [LockedReturned] = []
}

/// Keeps locked items encrypted in MyRoll's own folder, one folder for each item.
///
/// Locking: copy, check the copy, only then ask iOS to delete the original.
/// Unlocking: add the item to Photos, check it there, only then remove the private copy.
/// Whenever something is uncertain, both stay: a duplicate is better than a lost photo.
actor LockedVault {
    private nonisolated let itemsFolder: URL
    /// Folders on their way out. Moving one here is a single step, so an item is never half deleted.
    private nonisolated let removedFolder: URL
    /// Decrypted files for Photos, for as long as it takes to hand them over.
    private nonisolated let outgoingFolder: URL
    private nonisolated let keys: LockedKeyStore
    private let library: LockedLibrary
    private var records: [String: LockedRecord] = [:]
    private var damaged = 0
    private var isLoaded = false

    init(folder: URL, keys: LockedKeyStore, library: LockedLibrary) {
        itemsFolder = folder.appendingPathComponent("Items", isDirectory: true)
        removedFolder = folder.appendingPathComponent("Removed", isDirectory: true)
        outgoingFolder = FileManager.default.temporaryDirectory.appendingPathComponent("locked-outgoing-\(folder.lastPathComponent)", isDirectory: true)
        self.keys = keys
        self.library = library
    }

    private nonisolated func folder(of id: String) -> URL { itemsFolder.appendingPathComponent(id, isDirectory: true) }

    // MARK: Reading

    /// Reads every note. An unreadable one is counted and left alone.
    private func load() throws {
        guard !isLoaded else { return }
        let files = FileManager.default
        var found: [String: LockedRecord] = [:]
        var unreadable = 0
        do {
            try files.createDirectory(at: itemsFolder, withIntermediateDirectories: true)
            for name in try files.contentsOfDirectory(atPath: itemsFolder.path) where !name.hasPrefix(".") {
                let place = folder(of: name)
                if let record = try? LockedRecord.load(from: place), record.id == name {
                    found[name] = record
                } else if let contents = try? files.contentsOfDirectory(atPath: place.path), contents.allSatisfy({ $0 == LockedRecord.draftName }) {
                    // Stopped before anything was copied.
                    try? files.removeItem(at: place)
                } else {
                    unreadable += 1
                }
            }
        } catch {
            throw LockedError.cannotRead
        }
        records = found
        damaged = unreadable
        isLoaded = true
    }

    func contents() throws -> LockedContents {
        try load()
        var result = LockedContents(damaged: damaged)
        // An item whose original may be gone is counted too.
        let shown = records.values.filter { $0.state != .copying }
        guard !shown.isEmpty else { return result }
        let key: SymmetricKey?
        do {
            key = try keys.existing()
        } catch {
            result.keyUnavailable = true
            return result
        }
        for record in shown {
            guard let key, record.keyID == key.lockedID else {
                result.withoutKey += 1
                continue
            }
            guard let details = try? record.details(key: key) else {
                result.damaged += 1
                continue
            }
            if record.state != .deleting { result.items.append(LockedItem(id: record.id, lockedAt: record.lockedAt, details: details)) }
        }
        result.items.sort { $0.lockedAt == $1.lockedAt ? $0.id < $1.id : $0.lockedAt > $1.lockedAt }
        return result
    }

    /// Opens a locked file for showing it.
    nonisolated func open(_ part: LockedPart, of item: LockedItem) throws -> LockedFileReader {
        guard let key = try keys.existing() else { throw LockedError.keyMissing }
        return try LockedFileReader(url: folder(of: item.id).appendingPathComponent(part.file), key: key)
    }

    // MARK: Locking

    /// `progress` gets the number of items copied so far. Cancelling works until iOS is asked.
    func lock(_ ids: [String], tags: [String: [String]] = [:], progress: @escaping @Sendable (Int) -> Void = { _ in }) async -> LockOutcome {
        var outcome = LockOutcome()
        let key: SymmetricKey
        do {
            try load()
            key = try keys.existing() ?? keys.create()
        } catch {
            outcome.errors = ids.map { _ in error as? LockedError ?? .keyUnavailable }
            return outcome
        }

        var copies: [LockedRecord] = []
        for (index, id) in ids.enumerated() {
            guard !Task.isCancelled else { break }
            progress(index)
            // An earlier try may have left both copies.
            for old in records.values where old.originalID == id && old.state == .deleting { _ = await settle(old, answer: nil) }
            do {
                copies.append(try await copyIn(id, tags: tags[id] ?? [], key: key))
            } catch {
                outcome.errors.append(error as? LockedError ?? .cannotRead)
            }
        }
        if Task.isCancelled {
            for copy in copies { discard(copy) }
            outcome.errors = []
            outcome.cancelled = true
            return outcome
        }

        var waiting: [LockedRecord] = []
        for copy in copies {
            var next = copy
            next.state = .deleting
            do {
                // Copying a whole selection takes time, so an edit made meanwhile is noticed here.
                guard let id = copy.originalID, await library.isUnchanged(id, since: try copy.details(key: key)) else { throw LockedError.changed }
                try save(next)
                waiting.append(next)
            } catch {
                discard(copy)
                outcome.errors.append(error as? LockedError ?? .cannotWrite)
            }
        }
        guard !waiting.isEmpty else { return outcome }
        progress(ids.count)
        let answer = await library.delete(waiting.compactMap(\.originalID))
        outcome.refused = answer == .refused
        for record in waiting {
            switch await settle(record, answer: answer) {
            case .keep: if let id = record.originalID { outcome.locked.append(id) }
            case .discard: break
            case .wait: outcome.unclear += 1
            }
        }
        return outcome
    }

    /// Copies an item and proves that the copy opens again and equals the original.
    private func copyIn(_ id: String, tags: [String], key: SymmetricKey) async throws -> LockedRecord {
        var details = try await library.original(id)
        guard RestorePlan.canRestore(details.parts.map(\.type), supports: library.supports) else { throw LockedError.unsupported }
        details.tags = tags
        var record = LockedRecord(id: UUID().uuidString, keyID: key.lockedID, lockedAt: Date(), originalID: id)
        let place = folder(of: record.id)
        do {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try save(record)
            for index in details.parts.indices {
                details.parts[index].file = "\(index).locked"
                let part = details.parts[index]
                let url = place.appendingPathComponent(part.file)
                let writer = try LockedFileWriter(url: url, key: key)
                do {
                    try await library.read(part.type, of: id) { try writer.write($0) }
                } catch {
                    writer.cancel()
                    throw error
                }
                let digest = try writer.finish()
                guard writer.size > 0 || !RestorePlan.isEssential(part.type) else { throw LockedError.cannotRead }
                // The original is read a second time, so a read that stopped early is noticed.
                let again = Digester()
                try await library.read(part.type, of: id) { again.add($0) }
                guard try LockedFile.digest(of: url, key: key) == digest, again.finish() == digest else { throw LockedError.changed }
                details.parts[index].size = writer.size
                details.parts[index].digest = digest
            }
            try record.setDetails(details, key: key)
            try save(record)
            // Opened the way the next launch would: the note from the disk and the key from the Keychain.
            guard let savedKey = try keys.existing(), try LockedRecord.load(from: place).details(key: savedKey) == details else {
                throw LockedError.cannotWrite
            }
            return record
        } catch {
            discard(record)
            if error is CocoaError || error is POSIXError { throw LockedError.cannotWrite }
            throw error
        }
    }

    /// Keeps or removes the private copy, depending on what happened to the original.
    private func settle(_ record: LockedRecord, answer: LockedDeleteAnswer?) async -> LockedSettlement {
        guard let originalID = record.originalID else { return .keep }
        let decision = LockedSettlement.decide(answer: answer, original: await library.presence(of: originalID))
        switch decision {
        case .keep:
            var next = record
            next.state = .locked
            next.originalID = nil
            // Without room for the new note the old one stays, and the next launch comes here again.
            do { try save(next) } catch { records[record.id] = next }
        case .discard:
            discard(record)
        case .wait:
            break
        }
        return decision
    }

    // MARK: Unlocking

    /// Puts an item back in Photos. The private copy goes only after every file was read back and compared.
    func unlock(_ id: String) async throws -> LockedReturned {
        try load()
        guard var record = records[id] else { throw LockedError.damaged }
        guard let key = try keys.existing() else { throw LockedError.keyMissing }
        let details = try record.details(key: key)
        let types = details.parts.map(\.type)

        // An earlier try may have put it back already.
        var check = await compare(record.returned, with: details)
        record.returned = check.present
        record.state = .returning
        try save(record)
        var failure: Error?
        if record.returned.isEmpty, let whole = RestorePlan.whole(types, supports: library.supports) {
            do { record = try await give(whole, record: record, details: details, key: key) } catch { failure = error }
            check = await compare(record.returned, with: details)
        }
        for group in RestorePlan.separate(types) where group.contains(where: { check.isMissing($0.from) }) {
            do {
                record = try await give(group, record: record, details: details, key: key)
            } catch {
                failure = error
                break
            }
        }
        check = await compare(record.returned, with: details)

        guard check.isComplete(types) else {
            record.returned = check.present
            record.state = .locked
            try? save(record)
            if check.present.isEmpty { throw failure as? LockedError ?? LockedError.notRestored }
            throw LockedError.notConfirmed
        }
        discard(record)
        return LockedReturned(assetIDs: check.present.map(\.assetID), tags: details.tags)
    }

    /// Adds one item to Photos and notes its id.
    private func give(_ pieces: [RestorePlan.Piece], record: LockedRecord, details: LockedDetails, key: SymmetricKey) async throws -> LockedRecord {
        let place = folder(of: record.id)
        let outgoing = outgoingFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: outgoing, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outgoing) }
        var files: [LockedOutgoing] = []
        for piece in pieces {
            guard let part = details.parts.first(where: { $0.type == piece.from }) else { throw LockedError.damaged }
            let url = outgoing.appendingPathComponent("\(piece.from)").appendingPathExtension((part.name as NSString).pathExtension)
            guard try LockedFile.decrypt(place.appendingPathComponent(part.file), to: url, key: key) == part.digest else { throw LockedError.damaged }
            files.append(LockedOutgoing(type: piece.to, name: part.name, uti: part.uti, url: url))
        }
        let before = record
        let newID = try await library.create(files, details: details) { id in
            // Noted before Photos saves it, so a crash right after doesn't lead to a second copy.
            var next = before
            next.returned.append(LockedReturn(assetID: id, pieces: pieces))
            try? next.save(in: place)
        }
        var next = record
        next.returned.append(LockedReturn(assetID: newID, pieces: pieces))
        records[next.id] = next
        try? next.save(in: place)
        return next
    }

    private struct Comparison {
        /// Returned items that exist in Photos.
        var present: [LockedReturn] = []
        /// Files that are in Photos, byte for byte.
        var same = Set<Int>()
        /// Files that are there but couldn't be confirmed. Never added a second time.
        var unsure = Set<Int>()

        func isMissing(_ type: Int) -> Bool { !same.contains(type) && !unsure.contains(type) }
        func isComplete(_ types: [Int]) -> Bool { types.allSatisfy { !RestorePlan.isEssential($0) || same.contains($0) } }
    }

    private func compare(_ returned: [LockedReturn], with details: LockedDetails) async -> Comparison {
        var result = Comparison()
        for item in returned {
            guard let types = await library.types(of: item.assetID) else { continue }
            result.present.append(item)
            for piece in item.pieces where RestorePlan.isEssential(piece.from) && types.contains(piece.to) {
                let digester = Digester()
                do {
                    try await library.read(piece.to, of: item.assetID) { digester.add($0) }
                } catch {
                    result.unsure.insert(piece.from)
                    continue
                }
                let digest = digester.finish()
                if details.parts.contains(where: { $0.type == piece.from && $0.digest == digest }) {
                    result.same.insert(piece.from)
                } else {
                    result.unsure.insert(piece.from)
                }
            }
        }
        return result
    }

    // MARK: Deleting

    /// Deletes locked items for good. Items without their key are never touched.
    func deletePermanently(_ ids: [String]) throws -> Int {
        try load()
        guard let key = try keys.existing() else { throw LockedError.keyMissing }
        return ids.compactMap { records[$0] }.filter { $0.keyID == key.lockedID && $0.state != .deleting }.filter { discard($0) }.count
    }

    @discardableResult
    private func discard(_ record: LockedRecord) -> Bool {
        let files = FileManager.default
        let away = removedFolder.appendingPathComponent(record.id, isDirectory: true)
        do {
            try files.createDirectory(at: removedFolder, withIntermediateDirectories: true)
            try files.moveItem(at: folder(of: record.id), to: away)
        } catch {
            return false
        }
        records[record.id] = nil
        try? files.removeItem(at: away)
        return true
    }

    private func save(_ record: LockedRecord) throws {
        try record.save(in: folder(of: record.id))
        records[record.id] = record
    }

    // MARK: After an interruption

    /// Finishes whatever an earlier run left half done. Call once, before anything else.
    func settleLeftovers() async throws -> LockedLeftovers {
        try? FileManager.default.removeItem(at: outgoingFolder)
        try? FileManager.default.removeItem(at: removedFolder)
        try load()
        var result = LockedLeftovers()
        // Without its key, an item is left exactly as it is.
        guard records.values.contains(where: { $0.state != .locked }), let key = try keys.existing() else { return result }
        for record in records.values where record.keyID == key.lockedID {
            switch record.state {
            case .locked:
                break
            case .copying:
                // Photos was never asked to delete the original.
                discard(record)
            case .deleting:
                if await settle(record, answer: nil) == .keep, let id = record.originalID { result.locked.append(id) }
            case .returning:
                guard let details = try? record.details(key: key) else { continue }
                let check = await compare(record.returned, with: details)
                if check.isComplete(details.parts.map(\.type)) {
                    discard(record)
                    result.returned.append(LockedReturned(assetIDs: check.present.map(\.assetID), tags: details.tags))
                } else {
                    var next = record
                    next.returned = check.present
                    next.state = .locked
                    try? save(next)
                }
            }
        }
        return result
    }
}

/// Collects a file's SHA-256 while it is read.
private final class Digester {
    private var hash = SHA256()
    func add(_ data: Data) { hash.update(data: data) }
    func finish() -> Data { Data(hash.finalize()) }
}
