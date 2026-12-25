import CryptoKit
import Foundation

enum LockedError: LocalizedError, Equatable {
    /// The Keychain didn't answer, or refused to save the key.
    case keyUnavailable
    /// This item was locked with a key that isn't on this iPhone.
    case keyMissing
    case damaged
    case cannotRead
    case cannotWrite
    case changed
    case burst
    case notAllowed
    case unsupported
    case noAccess
    case notRestored
    case notConfirmed

    var errorDescription: String? {
        switch self {
        case .keyUnavailable: return "MyRoll couldn’t reach the key for Locked. Unlock your iPhone and try again."
        case .keyMissing: return "The key for this item isn’t on this iPhone. The file was kept."
        case .damaged: return "This locked file is damaged. It was kept."
        case .cannotRead: return "Couldn’t read the whole original. If it’s in iCloud, check your connection."
        case .cannotWrite: return "Couldn’t save the private copy. Your iPhone may be full."
        case .changed: return "The original changed while it was being copied. Try again."
        case .burst: return "Burst photos can’t be locked. Keep the shots you want as single photos first."
        case .notAllowed: return "iOS doesn’t let MyRoll remove this item from Photos."
        case .unsupported: return "Photos couldn’t take this kind of item back later, so MyRoll didn’t lock it."
        case .noAccess: return "Allow photo access in iPhone Settings first."
        case .notRestored: return "Photos couldn’t take this item back. It’s still in Locked."
        case .notConfirmed: return "It was put back in Photos, but MyRoll couldn’t confirm the copy is complete. The locked one was kept too."
        }
    }
}

/// How one locked file looks on disk: a header, then pieces of up to 1 MB, each encrypted with AES-GCM.
///
/// Every piece is tied to its file, its place and whether it is the last one. A piece that was changed,
/// swapped, repeated or cut off no longer opens. Videos can be read from the middle without decrypting the rest.
enum LockedFile {
    static let pieceSize = 1 << 20
    static let magic = Data("MRL1".utf8)
    static let idSize = 16
    static let headerSize = 20
    /// AES-GCM adds a 12-byte nonce and a 16-byte seal to every piece.
    static let overhead = 28

    static func tie(id: Data, index: Int64, isLast: Bool) -> Data {
        var data = id
        withUnsafeBytes(of: index.bigEndian) { data.append(contentsOf: $0) }
        data.append(isLast ? 1 : 0)
        return data
    }

    /// SHA-256 of what is inside, after decrypting all of it.
    static func digest(of url: URL, key: SymmetricKey) throws -> Data {
        let reader = try LockedFileReader(url: url, key: key)
        var hash = SHA256()
        try reader.forEachPiece { hash.update(data: $0) }
        return Data(hash.finalize())
    }

    /// Writes the decrypted file. Only used to hand an item back to Photos.
    static func decrypt(_ url: URL, to target: URL, key: SymmetricKey) throws -> Data {
        let reader = try LockedFileReader(url: url, key: key)
        guard FileManager.default.createFile(atPath: target.path, contents: nil, attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]) else {
            throw LockedError.cannotWrite
        }
        let handle = try FileHandle(forWritingTo: target)
        defer { try? handle.close() }
        var hash = SHA256()
        try reader.forEachPiece { piece in
            hash.update(data: piece)
            try handle.write(contentsOf: piece)
        }
        try handle.synchronize()
        return Data(hash.finalize())
    }
}

/// Encrypts while the original is being read, so an unencrypted copy never touches the disk.
final class LockedFileWriter {
    private let handle: FileHandle
    private let key: SymmetricKey
    private let id: Data
    private var waiting = Data()
    private var index: Int64 = 0
    private var hash = SHA256()
    private(set) var size: Int64 = 0

    init(url: URL, key: SymmetricKey) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw LockedError.cannotWrite }
        handle = try FileHandle(forWritingTo: url)
        self.key = key
        id = Data((0..<LockedFile.idSize).map { _ in UInt8.random(in: 0...255) })
        try handle.write(contentsOf: LockedFile.magic + id)
    }

    func write(_ data: Data) throws {
        hash.update(data: data)
        size += Int64(data.count)
        waiting.append(data)
        // The last piece is marked, so one always waits until it is known whether more follows.
        var start = waiting.startIndex
        while waiting.endIndex - start > LockedFile.pieceSize {
            let end = start + LockedFile.pieceSize
            try seal(waiting[start..<end], isLast: false)
            start = end
        }
        if start > waiting.startIndex { waiting = Data(waiting[start...]) }
    }

    /// Returns the SHA-256 of everything written, once it is safely on disk.
    func finish() throws -> Data {
        try seal(waiting, isLast: true)
        waiting = Data()
        try handle.synchronize()
        try handle.close()
        return Data(hash.finalize())
    }

    func cancel() { try? handle.close() }

    private func seal(_ piece: Data, isLast: Bool) throws {
        let box = try AES.GCM.seal(piece, using: key, authenticating: LockedFile.tie(id: id, index: index, isLast: isLast))
        guard let sealed = box.combined else { throw LockedError.cannotWrite }
        try handle.write(contentsOf: sealed)
        index += 1
    }
}

/// Reads a locked file, whole or in part. Use one reader from one place at a time.
final class LockedFileReader {
    private let handle: FileHandle
    private let key: SymmetricKey
    private let id: Data
    private let pieces: Int64
    /// Size of the file inside, in bytes.
    let size: Int64

    init(url: URL, key: SymmetricKey) throws {
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw LockedError.damaged }
        let total = Int64(try handle.seekToEnd())
        try handle.seek(toOffset: 0)
        let header = try handle.read(upToCount: LockedFile.headerSize) ?? Data()
        let body = total - Int64(LockedFile.headerSize)
        let sealedSize = Int64(LockedFile.pieceSize + LockedFile.overhead)
        let count = (body + sealedSize - 1) / sealedSize
        guard header.count == LockedFile.headerSize, header.prefix(4) == LockedFile.magic, body >= Int64(LockedFile.overhead),
              body - (count - 1) * sealedSize >= Int64(LockedFile.overhead) else { throw LockedError.damaged }
        self.handle = handle
        self.key = key
        id = Data(header.suffix(LockedFile.idSize))
        pieces = count
        size = body - count * Int64(LockedFile.overhead)
    }

    deinit { try? handle.close() }

    private func piece(_ index: Int64) throws -> Data {
        let sealedSize = LockedFile.pieceSize + LockedFile.overhead
        try handle.seek(toOffset: UInt64(LockedFile.headerSize) + UInt64(index) * UInt64(sealedSize))
        guard let sealed = try handle.read(upToCount: sealedSize) else { throw LockedError.damaged }
        do {
            let box = try AES.GCM.SealedBox(combined: sealed)
            return try AES.GCM.open(box, using: key, authenticating: LockedFile.tie(id: id, index: index, isLast: index == pieces - 1))
        } catch {
            throw LockedError.damaged
        }
    }

    func forEachPiece(_ body: (Data) throws -> Void) throws {
        for index in 0..<pieces {
            try autoreleasepool { try body(try piece(index)) }
        }
    }

    /// Part of the file inside. Shorter than asked only at the end.
    func read(offset: Int64, length: Int) throws -> Data {
        let end = min(size, offset + Int64(length))
        var result = Data()
        var position = offset
        while position < end {
            let index = position / Int64(LockedFile.pieceSize)
            let start = index * Int64(LockedFile.pieceSize)
            let part = try autoreleasepool { () -> Data in
                let opened = try piece(index)
                let from = Int(position - start), to = Int(min(end - start, Int64(opened.count)))
                guard from < to else { throw LockedError.damaged }
                return Data(opened.dropFirst(from).prefix(to - from))
            }
            result.append(part)
            position += Int64(part.count)
        }
        return result
    }

    func readAll() throws -> Data {
        var result = Data()
        result.reserveCapacity(Int(size))
        try forEachPiece { result.append($0) }
        return result
    }
}
