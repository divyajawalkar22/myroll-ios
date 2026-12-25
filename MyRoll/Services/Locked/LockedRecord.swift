import CryptoKit
import Foundation

/// One saved file of a locked item.
struct LockedPart: Codable, Equatable, Sendable {
    /// Apple's number for the kind of file (`PHAssetResourceType`).
    let type: Int
    let name: String
    let uti: String
    /// Its encrypted file, in the item's folder.
    var file = ""
    var size: Int64 = 0
    /// SHA-256 of the original.
    var digest = Data()
}

struct LockedPlace: Codable, Equatable, Sendable {
    let latitude, longitude, altitude, horizontalAccuracy, verticalAccuracy: Double
    let time: Date
}

struct LockedAlbum: Codable, Equatable, Sendable {
    let id: String
    let title: String
}

/// Everything about an item that must come back when it is unlocked.
struct LockedDetails: Codable, Equatable, Sendable {
    var created: Date?
    /// Only used to notice a change while copying.
    var modified: Date?
    var place: LockedPlace?
    var isFavorite = false
    var isVideo = false
    var duration: Double = 0
    var width = 0
    var height = 0
    var albums: [LockedAlbum] = []
    var tags: [String] = []
    var parts: [LockedPart] = []
}

/// An item that unlocking made in Photos.
struct LockedReturn: Codable, Equatable, Sendable {
    let assetID: String
    let pieces: [RestorePlan.Piece]
}

/// The note in each item's folder that says how far a move got. It is saved before every step that can't be
/// taken back, so the next launch knows what to do. Names, dates, places and albums in it are encrypted.
struct LockedRecord: Codable, Equatable, Sendable {
    enum State: String, Codable {
        /// Being copied. Photos hasn't been asked to delete anything.
        case copying
        /// The copy is complete and checked. iOS may have deleted the original.
        case deleting
        case locked
        /// Being put back in Photos.
        case returning
    }

    static let fileName = "item.json"
    static let draftName = "item.json.new"

    let id: String
    let keyID: String
    let lockedAt: Date
    /// Set until the original is settled.
    var originalID: String?
    var state = State.copying
    var returned: [LockedReturn] = []
    private var sealed = Data()

    init(id: String, keyID: String, lockedAt: Date, originalID: String) {
        self.id = id
        self.keyID = keyID
        self.lockedAt = lockedAt
        self.originalID = originalID
    }

    mutating func setDetails(_ details: LockedDetails, key: SymmetricKey) throws {
        let box = try AES.GCM.seal(JSONEncoder().encode(details), using: key, authenticating: Data(id.utf8))
        guard let combined = box.combined else { throw LockedError.cannotWrite }
        sealed = combined
    }

    func details(key: SymmetricKey) throws -> LockedDetails {
        guard key.lockedID == keyID else { throw LockedError.keyMissing }
        do {
            let data = try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key, authenticating: Data(id.utf8))
            return try JSONDecoder().decode(LockedDetails.self, from: data)
        } catch {
            throw LockedError.damaged
        }
    }

    /// Replaces the note in one step. After a crash there is the old one or the new one, never half of one.
    func save(in folder: URL) throws {
        let draft = folder.appendingPathComponent(Self.draftName), target = folder.appendingPathComponent(Self.fileName)
        do {
            try JSONEncoder().encode(self).write(to: draft)
            let handle = try FileHandle(forUpdating: draft)
            try handle.synchronize()
            try handle.close()
        } catch {
            throw LockedError.cannotWrite
        }
        guard rename(draft.path, target.path) == 0 else { throw LockedError.cannotWrite }
    }

    static func load(from folder: URL) throws -> LockedRecord {
        try JSONDecoder().decode(LockedRecord.self, from: Data(contentsOf: folder.appendingPathComponent(fileName)))
    }
}

/// What to do with a private copy once iOS has answered about the original.
enum LockedSettlement: Equatable {
    /// The original is gone, or nobody can tell. The private copy stays and shows in Locked.
    case keep
    /// The original is certainly still in Photos, so the private copy goes.
    case discard
    /// Both exist for now. Looked at again on the next launch.
    case wait

    /// `answer` is nil on a later launch, when iOS's answer is no longer known.
    static func decide(answer: LockedDeleteAnswer?, original: LockedPresence) -> LockedSettlement {
        guard original == .present else { return .keep }
        switch answer {
        case .refused, nil: return .discard
        case .deleted, .unclear: return .wait
        }
    }
}

enum LockedDeleteAnswer: Sendable {
    case deleted, refused, unclear
}

enum LockedPresence: Sendable {
    case present, absent
    /// With access to selected photos only, a photo that can't be found may still exist.
    case unknown
}
