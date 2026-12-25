import AVFoundation
import CryptoKit
import Photos
import Security
import XCTest
@testable import MyRoll

private let photo = PHAssetResourceType.photo.rawValue
private let video = PHAssetResourceType.video.rawValue
private let paired = PHAssetResourceType.pairedVideo.rawValue
private let edited = PHAssetResourceType.fullSizePhoto.rawValue
private let adjustment = PHAssetResourceType.adjustmentData.rawValue

private func randomData(_ count: Int) -> Data {
    var generator = SystemRandomNumberGenerator()
    var data = Data(capacity: count + 8)
    while data.count < count { withUnsafeBytes(of: generator.next()) { data.append(contentsOf: $0) } }
    return Data(data.prefix(count))
}

private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("locked-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

// MARK: - Encryption

final class LockedFileTests: XCTestCase {
    private var folder: URL!
    private let key = SymmetricKey(size: .bits256)
    private let piece = LockedFile.pieceSize

    override func setUpWithError() throws { folder = try temporaryFolder() }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func encrypt(_ data: Data, step: Int = 300_000) throws -> URL {
        let url = folder.appendingPathComponent(UUID().uuidString)
        let writer = try LockedFileWriter(url: url, key: key)
        var start = 0
        while start < data.count {
            try writer.write(data[start..<min(start + step, data.count)])
            start += step
        }
        XCTAssertEqual(try writer.finish(), Data(SHA256.hash(data: data)))
        XCTAssertEqual(writer.size, Int64(data.count))
        return url
    }

    func testEverySizeComesBackUnchanged() throws {
        for size in [0, 1, piece - 1, piece, piece + 1, 2 * piece, 2 * piece + 500] {
            let data = randomData(size)
            for step in [300_000, 5 * piece] {
                let url = try encrypt(data, step: step)
                let reader = try LockedFileReader(url: url, key: key)
                XCTAssertEqual(reader.size, Int64(size))
                XCTAssertEqual(try reader.readAll(), data)
                XCTAssertEqual(try LockedFile.digest(of: url, key: key), Data(SHA256.hash(data: data)))
            }
        }
    }

    func testAVideoCanBeReadFromTheMiddle() throws {
        let data = randomData(2 * piece + 500)
        let reader = try LockedFileReader(url: try encrypt(data), key: key)
        for (offset, length) in [(0, 2), (piece - 10, 20), (piece, piece), (10, 2 * piece), (2 * piece + 400, 5000)] {
            XCTAssertEqual(try reader.read(offset: Int64(offset), length: length), Data(data[offset..<min(offset + length, data.count)]))
        }
        XCTAssertEqual(try reader.read(offset: Int64(data.count), length: 10), Data())
    }

    func testTheFileDoesNotContainThePhoto() throws {
        let data = Data(repeating: 7, count: 5000)
        XCTAssertNil(try Data(contentsOf: try encrypt(data)).range(of: Data(repeating: 7, count: 32)))
    }

    func testAnotherKeyOpensNothing() throws {
        let url = try encrypt(randomData(100))
        XCTAssertThrowsError(try LockedFile.digest(of: url, key: SymmetricKey(size: .bits256)))
    }

    func testChangedCutOrSwappedFilesAreNoticed() throws {
        let sealed = piece + LockedFile.overhead, header = LockedFile.headerSize
        let good = try Data(contentsOf: try encrypt(randomData(3 * piece)))
        var flipped = good
        flipped[header + 5000] ^= 1
        let cutAtAPiece = Data(good.prefix(header + 2 * sealed))
        let cutInside = Data(good.prefix(good.count - 100))
        let swapped = Data(good.prefix(header)) + Data(good[(header + sealed)..<(header + 2 * sealed)])
            + Data(good[header..<(header + sealed)]) + Data(good[(header + 2 * sealed)...])
        for (name, bytes) in ["flipped": flipped, "cut at a piece": cutAtAPiece, "cut inside": cutInside, "swapped": swapped, "empty": Data()] {
            let url = folder.appendingPathComponent(UUID().uuidString)
            try bytes.write(to: url)
            XCTAssertThrowsError(try LockedFile.digest(of: url, key: key), name)
        }
    }
}

// MARK: - Going back to Photos

final class RestorePlanTests: XCTestCase {
    func testEverythingReturnsAsOneItemWhenPhotosTakesIt() {
        let plan = RestorePlan.whole([photo, edited, adjustment]) { _ in true }
        XCTAssertEqual(plan?.map(\.to), [photo, edited, adjustment])
    }

    func testAnEditPhotosDoesNotTakeReturnsAsTwoItems() {
        let types = [photo, paired, edited, adjustment]
        XCTAssertNil(RestorePlan.whole(types) { $0.count < 3 })
        XCTAssertEqual(RestorePlan.separate(types).map { $0.map(\.to) }, [[photo, paired], [photo]])
        XCTAssertTrue(RestorePlan.canRestore(types) { $0.count < 3 })
    }

    func testAnItemThatCouldNotReturnIsNotLocked() {
        XCTAssertFalse(RestorePlan.canRestore([photo]) { _ in false })
        XCTAssertFalse(RestorePlan.canRestore([], supports: { _ in true }))
        XCTAssertFalse(RestorePlan.canRestore([photo, 999]) { !$0.contains(999) }, "A kind of file MyRoll doesn't know would be lost")
        XCTAssertFalse(RestorePlan.canRestore([adjustment]) { _ in true })
    }

    func testTheEditedVersionIsShown() {
        XCTAssertEqual(RestorePlan.main([photo, edited], isVideo: false), edited)
        XCTAssertEqual(RestorePlan.main([photo, paired], isVideo: false), photo)
    }
}

// MARK: - The vault

private final class TestKeys: LockedKeyStore, @unchecked Sendable {
    var key: SymmetricKey?
    var isBroken = false
    var created = 0

    func existing() throws -> SymmetricKey? {
        if isBroken { throw LockedError.keyUnavailable }
        return key
    }

    func create() throws -> SymmetricKey {
        if isBroken { throw LockedError.keyUnavailable }
        let new = SymmetricKey(size: .bits256)
        key = new
        created += 1
        return new
    }
}

/// A Photos library in memory, with the ways it can go wrong.
private final class TestLibrary: LockedLibrary, @unchecked Sendable {
    struct Asset {
        var files: [Int: Data]
        var details = LockedDetails()
    }

    var assets: [String: Asset] = [:]
    var answer = LockedDeleteAnswer.deleted
    /// Overrides what iOS really did, for example a delete that went through although it reported an error.
    var deletesAnyway = false
    var keepsAnyway = false
    var hasLimitedAccess = false
    /// Reading stops early without an error, on this read of an item.
    var shortRead: Int?
    var failsReading = false
    var reads = 0
    var asked: [[String]] = []
    var beforeDelete: () -> Void = {}
    var afterRead: () -> Void = {}
    var failsCreating = false
    var changesNewFiles = false
    var unsupported: ([Int]) -> Bool = { _ in false }
    /// Kinds of files Photos silently leaves out of a new item.
    var dropped = Set<Int>()
    private var nextID = 1

    func original(_ id: String) async throws -> LockedDetails {
        guard let asset = assets[id] else { throw LockedError.cannotRead }
        var details = asset.details
        details.parts = asset.files.keys.sorted().map { LockedPart(type: $0, name: "IMG_\($0).HEIC", uti: "public.heic") }
        return details
    }

    func isUnchanged(_ id: String, since details: LockedDetails) async -> Bool { assets[id]?.details.modified == details.modified }

    func read(_ type: Int, of id: String, into sink: @escaping (Data) throws -> Void) async throws {
        reads += 1
        guard !failsReading, let data = assets[id]?.files[type] else { throw LockedError.cannotRead }
        let half = data.count / 2
        try sink(Data(data.prefix(half)))
        if shortRead != reads { try sink(Data(data.dropFirst(half))) }
        afterRead()
    }

    func types(of id: String) async -> [Int]? { assets[id].map { Array($0.files.keys) } }

    func presence(of id: String) async -> LockedPresence {
        if assets[id] != nil { return .present }
        return hasLimitedAccess ? .unknown : .absent
    }

    func delete(_ ids: [String]) async -> LockedDeleteAnswer {
        asked.append(ids)
        beforeDelete()
        if (answer == .deleted || deletesAnyway) && !keepsAnyway { for id in ids { assets[id] = nil } }
        return answer
    }

    func supports(_ types: [Int]) -> Bool { !unsupported(types) }

    func create(_ files: [LockedOutgoing], details: LockedDetails, onID: @escaping @Sendable (String) -> Void) async throws -> String {
        let id = "new-\(nextID)"
        nextID += 1
        onID(id)
        if failsCreating { throw LockedError.notRestored }
        var contents: [Int: Data] = [:]
        for file in files where !dropped.contains(file.type) {
            contents[file.type] = try Data(contentsOf: file.url) + (changesNewFiles ? Data([0]) : Data())
        }
        var saved = details
        saved.parts = []
        assets[id] = Asset(files: contents, details: saved)
        return id
    }
}

final class LockedVaultTests: XCTestCase {
    private var folder: URL!
    private var keys: TestKeys!
    private var library: TestLibrary!
    private let picture = randomData(LockedFile.pieceSize + 1234)
    private let motion = randomData(70_000)

    private var details: LockedDetails {
        LockedDetails(created: Date(timeIntervalSince1970: 1_700_000_000.123), modified: Date(timeIntervalSince1970: 1_700_000_500),
                      place: LockedPlace(latitude: 18.5204, longitude: 73.8567, altitude: 560.1, horizontalAccuracy: 4.7, verticalAccuracy: -1, time: Date(timeIntervalSince1970: 1_700_000_000)),
                      isFavorite: true, albums: [LockedAlbum(id: "album", title: "Trips")])
    }

    override func setUpWithError() throws {
        folder = try temporaryFolder()
        keys = TestKeys()
        library = TestLibrary()
        library.assets["a"] = TestLibrary.Asset(files: [photo: picture, paired: motion], details: details)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// A new vault on the same folder, like the next launch.
    private func vault() -> LockedVault { LockedVault(folder: folder, keys: keys, library: library) }

    private var items: URL { folder.appendingPathComponent("Items") }

    private func folders() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: items.path)) ?? [] }

    /// Everything that is on the disk at this moment, to go back to: a crash at exactly this point.
    private func photograph() -> URL {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("locked-tests-\(UUID().uuidString)")
        try? FileManager.default.copyItem(at: folder, to: copy)
        return copy
    }

    private func goBack(to copy: URL) throws {
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: copy, to: folder)
    }

    private func onlyItem(in vault: LockedVault) async throws -> LockedItem {
        let contents = try await vault.contents()
        XCTAssertEqual(contents.items.count, 1)
        return try XCTUnwrap(contents.items.first)
    }

    // MARK: Locking and unlocking

    func testLockingKeepsEverythingAndUnlockingBringsItBack() async throws {
        let first = vault()
        let outcome = await first.lock(["a"], tags: ["a": ["Beach"]])
        XCTAssertEqual(outcome.locked, ["a"])
        XCTAssertTrue(outcome.errors.isEmpty)
        XCTAssertTrue(library.assets.isEmpty)

        let next = vault()
        let item = try await onlyItem(in: next)
        XCTAssertEqual(item.details.tags, ["Beach"])
        let part = try XCTUnwrap(item.mainPart)
        XCTAssertEqual(try next.open(part, of: item).readAll(), picture)

        let returned = try await next.unlock(item.id)
        XCTAssertEqual(returned, LockedReturned(assetIDs: ["new-1"], tags: ["Beach"]))
        let asset = try XCTUnwrap(library.assets["new-1"])
        XCTAssertEqual(asset.files, [photo: picture, paired: motion])
        XCTAssertEqual(asset.details.created, details.created)
        XCTAssertEqual(asset.details.place, details.place)
        XCTAssertEqual(asset.details.albums, details.albums)
        XCTAssertTrue(asset.details.isFavorite)
        XCTAssertTrue(folders().isEmpty)
    }

    func testNamesAndPlacesAreNotReadableOnDisk() async throws {
        _ = await vault().lock(["a"], tags: ["a": ["Secret"]])
        let note = try String(contentsOf: items.appendingPathComponent(try XCTUnwrap(folders().first)).appendingPathComponent(LockedRecord.fileName), encoding: .utf8)
        for word in ["Secret", "Trips", "IMG_", "18.52"] { XCTAssertFalse(note.contains(word), word) }
    }

    func testARefusedDeleteRemovesThePrivateCopy() async throws {
        library.answer = .refused
        let first = vault()
        let outcome = await first.lock(["a"])
        XCTAssertTrue(outcome.refused)
        XCTAssertTrue(outcome.locked.isEmpty)
        XCTAssertNotNil(library.assets["a"])
        XCTAssertTrue(folders().isEmpty)
        let contents = try await first.contents()
        XCTAssertTrue(contents.isEmpty)
    }

    func testARefusalKeepsBothWhenTheOriginalCannotBeSeen() async throws {
        library.answer = .refused
        library.hasLimitedAccess = true
        library.beforeDelete = { [library] in library?.assets["a"] = nil }
        let first = vault()
        _ = await first.lock(["a"])
        _ = try await onlyItem(in: first)
    }

    func testAnUnclearAnswerKeepsBothUntilTheNextLaunch() async throws {
        library.answer = .unclear
        let outcome = await vault().lock(["a"])
        XCTAssertEqual(outcome.unclear, 1)
        XCTAssertEqual(folders().count, 1, "Both copies stay")
        XCTAssertNotNil(library.assets["a"])

        _ = try await vault().settleLeftovers()
        XCTAssertTrue(folders().isEmpty, "The original turned out to be there")
        XCTAssertNotNil(library.assets["a"])
    }

    func testAnErrorAfterARealDeleteKeepsThePrivateCopy() async throws {
        library.answer = .unclear
        library.deletesAnyway = true
        let first = vault()
        let outcome = await first.lock(["a"])
        XCTAssertEqual(outcome.locked, ["a"])
        _ = try await onlyItem(in: first)
    }

    func testADeleteThatDidNothingKeepsBoth() async throws {
        library.keepsAnyway = true
        let outcome = await vault().lock(["a"])
        XCTAssertEqual(outcome.unclear, 1)
        XCTAssertEqual(folders().count, 1)
    }

    func testTryingAgainLeavesOnePrivateCopy() async throws {
        library.answer = .unclear
        let first = vault()
        _ = await first.lock(["a"])
        library.answer = .deleted
        let outcome = await first.lock(["a"])
        XCTAssertEqual(outcome.locked, ["a"])
        XCTAssertEqual(folders().count, 1)
    }

    // MARK: Nothing is deleted without a perfect copy

    func testAReadThatStopsEarlyIsNoticed() async throws {
        for read in [1, 2] {
            library.reads = 0
            library.shortRead = read
            let outcome = await vault().lock(["a"])
            XCTAssertEqual(outcome.errors, [.changed], "Read \(read)")
            XCTAssertTrue(library.asked.isEmpty)
            XCTAssertTrue(folders().isEmpty)
        }
    }

    func testAChangedOriginalIsNotDeleted() async throws {
        library.afterRead = { [library] in library?.assets["a"]?.details.modified = Date() }
        let outcome = await vault().lock(["a"])
        XCTAssertEqual(outcome.errors, [.changed])
        XCTAssertTrue(library.asked.isEmpty)
        XCTAssertTrue(folders().isEmpty)
    }

    func testOnlyCompleteCopiesAreAskedAbout() async throws {
        library.assets["b"] = TestLibrary.Asset(files: [photo: Data()])
        library.assets["c"] = TestLibrary.Asset(files: [photo: randomData(10)])
        let first = vault()
        let outcome = await first.lock(["a", "b", "c", "gone"])
        XCTAssertEqual(library.asked, [["a", "c"]])
        XCTAssertEqual(Set(outcome.locked), ["a", "c"])
        XCTAssertEqual(outcome.errors.count, 2)
        XCTAssertNotNil(library.assets["b"])
    }

    func testCancellingDeletesNothing() async throws {
        let first = vault()
        library.assets["b"] = TestLibrary.Asset(files: [photo: randomData(10)])
        var task: Task<LockOutcome, Never>?
        library.afterRead = { task?.cancel() }
        let running = Task { await first.lock(["a", "b"]) }
        task = running
        let outcome = await running.value
        XCTAssertTrue(outcome.cancelled)
        XCTAssertTrue(library.asked.isEmpty)
        XCTAssertTrue(folders().isEmpty)
    }

    // MARK: Interrupted moves

    func testStoppedWhileCopying() async throws {
        var crash: URL?
        library.afterRead = { [self] in if crash == nil { crash = photograph() } }
        _ = await vault().lock(["a"])
        library.afterRead = {}
        library.assets["a"] = TestLibrary.Asset(files: [photo: picture], details: details)
        try goBack(to: try XCTUnwrap(crash))
        XCTAssertEqual(folders().count, 1)

        let next = vault()
        let leftovers = try await next.settleLeftovers()
        XCTAssertEqual(leftovers, LockedLeftovers())
        XCTAssertTrue(folders().isEmpty)
        XCTAssertNotNil(library.assets["a"])
    }

    /// The moment iOS shows its question, then a crash.
    private func stopWhileAsking() async throws {
        var crash: URL?
        library.beforeDelete = { [self] in crash = photograph() }
        _ = await vault().lock(["a"])
        library.beforeDelete = {}
        try goBack(to: try XCTUnwrap(crash))
    }

    func testStoppedWhileAskingAndTheOriginalIsGone() async throws {
        try await stopWhileAsking()
        let next = vault()
        let leftovers = try await next.settleLeftovers()
        XCTAssertEqual(leftovers.locked, ["a"])
        let item = try await onlyItem(in: next)
        XCTAssertEqual(try next.open(try XCTUnwrap(item.mainPart), of: item).readAll(), picture)
    }

    func testStoppedWhileAskingAndTheOriginalIsStillThere() async throws {
        library.keepsAnyway = true
        try await stopWhileAsking()
        let next = vault()
        let leftovers = try await next.settleLeftovers()
        XCTAssertEqual(leftovers, LockedLeftovers())
        XCTAssertTrue(folders().isEmpty)
        XCTAssertNotNil(library.assets["a"])
    }

    func testStoppedWhileAskingWithSelectedPhotosOnly() async throws {
        try await stopWhileAsking()
        library.hasLimitedAccess = true
        let next = vault()
        _ = try await next.settleLeftovers()
        _ = try await onlyItem(in: next)
    }

    func testStoppedWhileReturningBeforePhotosSavedIt() async throws {
        let first = vault()
        _ = await first.lock(["a"])
        let id = try await onlyItem(in: first).id
        library.failsCreating = true
        do {
            _ = try await first.unlock(id)
            XCTFail("Photos refused it")
        } catch {
            XCTAssertEqual(error as? LockedError, .notRestored)
        }
        // The note as it was at that moment: an id that never became a photo.
        let place = items.appendingPathComponent(id)
        var note = try LockedRecord.load(from: place)
        note.state = .returning
        note.returned = [LockedReturn(assetID: "never", pieces: [RestorePlan.Piece(from: photo, to: photo)])]
        try note.save(in: place)
        library.failsCreating = false

        let next = vault()
        let leftovers = try await next.settleLeftovers()
        XCTAssertEqual(leftovers, LockedLeftovers())
        let item = try await onlyItem(in: next)
        _ = try await next.unlock(item.id)
        XCTAssertEqual(library.assets.count, 1)
    }

    func testStoppedWhileReturningAfterPhotosSavedIt() async throws {
        let first = vault()
        _ = await first.lock(["a"], tags: ["a": ["Beach"]])
        let id = try await onlyItem(in: first).id
        var crash: URL?
        library.afterRead = { [self] in if crash == nil { crash = photograph() } }
        _ = try await first.unlock(id)
        library.afterRead = {}
        try goBack(to: try XCTUnwrap(crash))
        XCTAssertEqual(folders().count, 1)

        let leftovers = try await vault().settleLeftovers()
        XCTAssertEqual(leftovers.returned, [LockedReturned(assetIDs: ["new-1"], tags: ["Beach"])])
        XCTAssertTrue(folders().isEmpty)
        XCTAssertEqual(library.assets.count, 1, "No second copy in Photos")
    }

    func testHalfDeletedFoldersAreFinished() async throws {
        let removed = folder.appendingPathComponent("Removed/x")
        try FileManager.default.createDirectory(at: removed, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: items.appendingPathComponent("just-made"), withIntermediateDirectories: true)
        let first = vault()
        _ = try await first.settleLeftovers()
        XCTAssertFalse(FileManager.default.fileExists(atPath: removed.path))
        let contents = try await first.contents()
        XCTAssertTrue(contents.isEmpty)
    }

    func testAnUnreadableNoteIsKept() async throws {
        let first = vault()
        _ = await first.lock(["a"])
        let id = try XCTUnwrap(folders().first)
        try Data("broken".utf8).write(to: items.appendingPathComponent(id).appendingPathComponent(LockedRecord.fileName))
        let next = vault()
        _ = try await next.settleLeftovers()
        let contents = try await next.contents()
        XCTAssertEqual(contents.damaged, 1)
        XCTAssertFalse(contents.isEmpty)
        XCTAssertEqual(folders(), [id])
    }

    // MARK: Unlocking is confirmed

    func testThePrivateCopyStaysWhenPhotosHasSomethingElse() async throws {
        let first = vault()
        _ = await first.lock(["a"])
        let id = try await onlyItem(in: first).id
        library.changesNewFiles = true
        for _ in 1...2 {
            do {
                _ = try await first.unlock(id)
                XCTFail("The new item differs")
            } catch {
                XCTAssertEqual(error as? LockedError, .notConfirmed)
            }
        }
        _ = try await onlyItem(in: first)
        XCTAssertEqual(library.assets.count, 1, "Trying again adds no second copy")
    }

    func testAnEditThatPhotosLeavesOutReturnsAsItsOwnItem() async throws {
        let look = randomData(5000)
        library.assets["a"] = TestLibrary.Asset(files: [photo: picture, edited: look, adjustment: randomData(50)], details: details)
        library.dropped = [edited, adjustment]
        let first = vault()
        _ = await first.lock(["a"])
        let id = try await onlyItem(in: first).id
        _ = try await first.unlock(id)
        XCTAssertEqual(library.assets["new-1"]?.files, [photo: picture])
        XCTAssertEqual(library.assets["new-2"]?.files, [photo: look])
        XCTAssertTrue(folders().isEmpty)
    }

    func testADamagedFileIsNotHandedToPhotos() async throws {
        let first = vault()
        _ = await first.lock(["a"])
        let id = try await onlyItem(in: first).id
        let url = items.appendingPathComponent(id).appendingPathComponent("0.locked")
        var bytes = try Data(contentsOf: url)
        bytes[500] ^= 1
        try bytes.write(to: url)
        do {
            _ = try await first.unlock(id)
            XCTFail("The file is damaged")
        } catch {
            XCTAssertEqual(error as? LockedError, .damaged)
        }
        XCTAssertTrue(library.assets.isEmpty)
        XCTAssertEqual(folders(), [id])
    }

    // MARK: The key

    func testAMissingKeyDeletesNothing() async throws {
        _ = await vault().lock(["a"])
        library.assets["b"] = TestLibrary.Asset(files: [photo: randomData(10)])
        library.answer = .unclear
        _ = await vault().lock(["b"])
        XCTAssertEqual(folders().count, 2)

        // A new iPhone, restored from a backup without the key.
        keys.key = nil
        let next = vault()
        let leftovers = try await next.settleLeftovers()
        XCTAssertEqual(leftovers, LockedLeftovers())
        var contents = try await next.contents()
        XCTAssertEqual(contents.withoutKey, 2)
        XCTAssertTrue(contents.items.isEmpty)
        XCTAssertFalse(contents.isEmpty, "It must open and explain, also without Pro")

        // Locking something new makes a new key and leaves the old items alone.
        library.answer = .deleted
        library.assets["c"] = TestLibrary.Asset(files: [photo: randomData(10)])
        _ = await next.lock(["c"])
        XCTAssertEqual(keys.created, 2)
        contents = try await next.contents()
        XCTAssertEqual(contents.withoutKey, 2)
        XCTAssertEqual(contents.items.count, 1)
        let deleted = try await next.deletePermanently(folders())
        XCTAssertEqual(deleted, 1, "Only the item that can be opened")
        XCTAssertEqual(folders().count, 2)
    }

    func testAnUnreachableKeychainNeverMakesANewKey() async throws {
        _ = await vault().lock(["a"])
        keys.isBroken = true
        library.assets["b"] = TestLibrary.Asset(files: [photo: randomData(10)])
        let next = vault()
        let outcome = await next.lock(["b"])
        XCTAssertEqual(outcome.errors, [.keyUnavailable])
        XCTAssertNotNil(library.assets["b"])
        let contents = try await next.contents()
        XCTAssertTrue(contents.keyUnavailable)
        XCTAssertEqual(keys.created, 1)

        keys.isBroken = false
        _ = try await onlyItem(in: vault())
    }

    func testTheKeychainKeepsTheKey() throws {
        let service = "com.myroll.gallery.locked.tests-\(UUID().uuidString)"
        let search: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        try XCTSkipIf(SecItemCopyMatching(search as CFDictionary, nil) == errSecMissingEntitlement, "This unsigned build has no Keychain")
        defer { SecItemDelete(search as CFDictionary) }
        let keychain = LockedKeychain(service: service)
        XCTAssertNil(try keychain.existing())
        let key = try keychain.create()
        XCTAssertEqual(try keychain.existing(), key)
        XCTAssertEqual(try keychain.create(), key, "A second key would make the first items unreadable")
    }
}

// MARK: - What the user is told

final class LockResultTests: XCTestCase {
    func testMessages() {
        var outcome = LockOutcome()
        outcome.locked = ["a"]
        var result = LockResult(outcome: outcome, total: 1)
        XCTAssertFalse(result.isProblem)
        XCTAssertTrue(result.message?.contains("Recently Deleted") == true)

        outcome.errors = [.burst]
        result = LockResult(outcome: outcome, total: 2)
        XCTAssertTrue(result.isProblem)
        XCTAssertTrue(result.message?.hasPrefix("Locked 1 of 2.") == true)

        var refused = LockOutcome()
        refused.refused = true
        XCTAssertFalse(LockResult(outcome: refused, total: 1).isProblem)

        var cancelled = LockOutcome()
        cancelled.cancelled = true
        XCTAssertNil(LockResult(outcome: cancelled, total: 1).message)
    }
}

@MainActor
final class LockedMetadataTests: XCTestCase {
    func testLockedPhotosLeaveNoTagsCoversOrAvatar() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = MetadataStore(fileURL: url)
        store.setTags(["Beach"], for: "a")
        store.setTags(["Beach"], for: "b")
        store.setCover("a", for: "album")
        store.setAvatar("a")
        store.forget(["a"])
        let saved = MetadataStore(fileURL: url)
        XCTAssertEqual(saved.tagsByItem, ["b": ["Beach"]])
        XCTAssertNil(saved.coverID(for: "album"))
        XCTAssertNil(saved.avatarID)
    }
}

// MARK: - Playing a locked video

final class LockedVideoTests: XCTestCase {
    /// Makes a one-second video, locks it, and reads a picture from it without an unencrypted file.
    func testALockedVideoPlaysFromItsEncryptedFile() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let movie = folder.appendingPathComponent("test.mov")
        try await makeMovie(at: movie)
        let library = TestLibrary()
        library.assets["v"] = TestLibrary.Asset(files: [video: try Data(contentsOf: movie)], details: LockedDetails(isVideo: true, duration: 1))
        let vault = LockedVault(folder: folder, keys: TestKeys(), library: library)
        _ = await vault.lock(["v"])
        let contents = try await vault.contents()
        var item = try XCTUnwrap(contents.items.first)
        // The pretend library calls everything a photo.
        var details = item.details
        details.parts = details.parts.map { part in
            var fixed = LockedPart(type: part.type, name: "test.mov", uti: "com.apple.quicktime-movie")
            fixed.file = part.file
            fixed.size = part.size
            fixed.digest = part.digest
            return fixed
        }
        item = LockedItem(id: item.id, lockedAt: item.lockedAt, details: details)

        let locked = try XCTUnwrap(LockedVideo(item: item, vault: vault))
        let duration = try await locked.asset.load(.duration)
        XCTAssertEqual(duration.seconds, 1, accuracy: 0.2)
        let image = try await AVAssetImageGenerator(asset: locked.asset).image(at: .zero).image
        XCTAssertEqual(image.width, 64)
    }

    private func makeMovie(at url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<10 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 10_000_000) }
            XCTAssertTrue(adaptor.append(try XCTUnwrap(buffer), withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10)))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 1, timescale: 1))
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }
}
