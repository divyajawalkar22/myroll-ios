import Photos
import XCTest
@testable import MyRoll

final class ShuffleTests: XCTestCase {
    private let ids = (0..<200).map { "photo-\($0)/L0/001" }

    private func shuffled(_ items: [String], seed: Int) -> [String] {
        Shuffle.apply(items, seed: seed) { $0 }
    }

    func testKeepsEveryItemAndRepeatsForTheSameSeed() {
        let first = shuffled(ids, seed: 7)
        XCTAssertEqual(first, shuffled(ids, seed: 7))
        XCTAssertEqual(Set(first), Set(ids))
        XCTAssertNotEqual(first, ids)
        XCTAssertNotEqual(first, shuffled(ids, seed: 8))
    }

    /// Trashing or moving a photo must not reshuffle the rest.
    func testRemovingAnItemKeepsTheOrderOfTheOthers() {
        let removed = ids[42]
        let expected = shuffled(ids, seed: 7).filter { $0 != removed }
        XCTAssertEqual(shuffled(ids.filter { $0 != removed }, seed: 7), expected)
    }
}

final class SortShortcutTests: XCTestCase {
    func testFindsTheBubbleUnderTheFinger() {
        for shortcut in SortShortcut.allCases {
            let point = CGPoint(x: shortcut.offset.width + 10, y: shortcut.offset.height - 10)
            XCTAssertEqual(SortShortcut.at(point), shortcut)
        }
        XCTAssertNil(SortShortcut.at(.zero))
    }
}

final class TabBarScrollTrackerTests: XCTestCase {
    func testHidesOnTheWayDownAndReturnsOnTheWayUp() {
        var tracker = TabBarScrollTracker()
        XCTAssertEqual(tracker.isBarShown(at: 0), true)
        XCTAssertEqual(tracker.isBarShown(at: 100), false)
        XCTAssertEqual(tracker.isBarShown(at: 300), false)
        XCTAssertNil(tracker.isBarShown(at: 290))
        XCTAssertEqual(tracker.isBarShown(at: 260), true)
        XCTAssertEqual(tracker.isBarShown(at: 0), true)
    }

    func testSmallMovesChangeNothing() {
        var tracker = TabBarScrollTracker()
        _ = tracker.isBarShown(at: 300)
        XCTAssertNil(tracker.isBarShown(at: 290))
        XCTAssertNil(tracker.isBarShown(at: 300))
    }
}

@MainActor
final class AppRouterTests: XCTestCase {
    func testTappingSortAgainAsksForANewShuffle() {
        let router = AppRouter()
        router.selectedTab = .home
        router.tap(.sort)
        XCTAssertEqual(router.selectedTab, .sort)
        XCTAssertNil(router.sortRequest)
        router.tap(.sort)
        XCTAssertEqual(router.sortRequest, .shuffle)
    }

    func testTappingAnOpenTabAgainSendsItBackToTheStart() {
        let router = AppRouter()
        router.tap(.home)
        XCTAssertNil(router.retaps[.home])
        router.tap(.home)
        XCTAssertEqual(router.retaps[.home], 1)
    }

    func testChangingTabsBringsTheBarBack() {
        let router = AppRouter()
        router.barScrolledAway = true
        router.selectedTab = .albums
        XCTAssertFalse(router.barScrolledAway)
    }
}

@MainActor
final class PhotoAccessTests: XCTestCase {
    func testEveryAnswerFromIOSHasItsOwnState() {
        XCTAssertEqual(PhotoLibrary.map(.notDetermined), .notDetermined)
        XCTAssertEqual(PhotoLibrary.map(.authorized), .full)
        XCTAssertEqual(PhotoLibrary.map(.limited), .limited)
        XCTAssertEqual(PhotoLibrary.map(.denied), .denied)
        XCTAssertEqual(PhotoLibrary.map(.restricted), .restricted)
    }

    func testIOSDoesNotAskForMorePhotosByItself() {
        let value = Bundle.main.object(forInfoDictionaryKey: "PHPhotoLibraryPreventAutomaticLimitedAccessAlert")
        XCTAssertEqual(value as? Bool, true)
    }
}
