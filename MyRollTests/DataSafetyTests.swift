import XCTest
@testable import MyRoll

final class TrashLedgerTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "TrashLedgerTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    func testReadsTrashSavedByEarlierVersions() throws {
        let saved = ["a": Date(timeIntervalSince1970: 100)]
        defaults.set(try JSONEncoder().encode(saved), forKey: "myroll.trash.v1")
        XCTAssertEqual(TrashLedger(defaults: defaults).entries, saved)
    }

    func testRestoreRemovesOnlyThatItem() {
        var trash = TrashLedger(defaults: defaults)
        trash.add(["a", "b"])
        trash.remove(["a"])
        XCTAssertFalse(trash.contains("a"))
        XCTAssertTrue(TrashLedger(defaults: defaults).contains("b"))
    }

    /// A restored iPhone: full access, but none of the saved ids match a photo yet.
    func testEntriesSurviveWhenNoIDsMatchAndFollowTheirPhotosLater() {
        let trashedAt = Date(timeIntervalSince1970: 500)
        var trash = TrashLedger(defaults: defaults)
        trash.add(["old-1", "old-2"], at: trashedAt)

        // Next launch on the new phone.
        trash = TrashLedger(defaults: defaults)
        XCTAssertEqual(trash.entries.count, 2)

        // iCloud Photos has downloaded one of them.
        trash.remap(["old-1": "new-1"])
        XCTAssertEqual(trash.date(of: "new-1"), trashedAt)
        XCTAssertTrue(TrashLedger(defaults: defaults).contains("old-2"))
    }
}

final class MovePlanTests: XCTestCase {
    func testItemAlreadyInTargetIsNotUndone() {
        let plan = MovePlan.make(itemIDs: ["a", "b"], destinationIDs: ["a"], sourceIDs: nil)
        XCTAssertEqual(plan, MovePlan(added: ["b"], removed: []))
    }

    func testMoveOutOfAnAlbumRemembersWhatWasRemoved() {
        let plan = MovePlan.make(itemIDs: ["a", "b"], destinationIDs: [], sourceIDs: ["b"])
        XCTAssertEqual(plan, MovePlan(added: ["a", "b"], removed: ["b"]))
    }
}

final class IdentityLinksTests: XCTestCase {
    func testOnlyPresentUnlinkedItemsNeedACloudID() {
        let ids = IdentityLinks.needingCloudID(
            referenced: ["a", "b", "c", "d"], present: ["a", "b", "c"], links: ["b": "cloud-b"], unavailable: ["c"]
        )
        XCTAssertEqual(ids, ["a"])
    }

    func testMissingItemsAreFoundByCloudID() {
        let missing = IdentityLinks.missing(
            referenced: ["a", "b", "c"], present: ["a"], links: ["a": "cloud-a", "b": "cloud-b"]
        )
        XCTAssertEqual(missing, ["b": "cloud-b"])
    }

    func testRemapListKeepsOrderAndDropsRepeats() {
        XCTAssertEqual(IdentityLinks.remapList(["x", "old", "y", "new"], using: ["old": "new"]), ["x", "new", "y"])
    }

    @MainActor
    func testTagsCoversAndOrderFollowTheirPhotos() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = MetadataStore(fileURL: url)
        store.setTags(["Beach", "Trip"], for: "old")
        store.setTags(["trip", "Family"], for: "new")
        store.setCover("old", for: "album-old")
        store.setAvatar("old")

        store.remapIDs(["old": "new", "album-old": "album-new"])

        let reopened = MetadataStore(fileURL: url)
        XCTAssertEqual(reopened.tags(for: "new"), ["trip", "Family", "Beach"])
        XCTAssertEqual(reopened.tags(for: "old"), [])
        XCTAssertEqual(reopened.coverID(for: "album-new"), "new")
        XCTAssertEqual(reopened.avatarID, "new")
    }
}
