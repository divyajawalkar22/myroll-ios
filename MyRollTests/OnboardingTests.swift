import XCTest
@testable import MyRoll

final class OnboardingFlowTests: XCTestCase {
    /// Every screen from the first to the last.
    private func walk(canRead: Bool, isPro: Bool) -> [OnboardingStep] {
        var flow = OnboardingFlow()
        var steps = [flow.step]
        while let next = flow.next(canRead: canRead, isPro: isPro), steps.count < 20 {
            flow.open(next)
            steps.append(next)
        }
        return steps
    }

    func testStepsComeInAndroidsOrder() {
        XCTAssertEqual(walk(canRead: false, isPro: false), [.hook, .mission, .practice, .tour, .access, .roll, .unlock])
        XCTAssertEqual(OnboardingStep.allCases.map(\.litBars), [1, 2, 3, 4, 5, 6, 7])
    }

    func testAccessIsSkippedWhenAlreadyGivenAndProWhenOwned() {
        XCTAssertEqual(walk(canRead: true, isPro: false), [.hook, .mission, .practice, .tour, .roll, .unlock])
        XCTAssertEqual(walk(canRead: true, isPro: true), [.hook, .mission, .practice, .tour, .roll])
    }

    func testGoingBack() {
        var flow = OnboardingFlow()
        XCTAssertFalse(flow.canGoBack)
        XCTAssertNil(flow.previous(canRead: false))
        flow.open(.mission)
        XCTAssertTrue(flow.canGoBack)
        XCTAssertEqual(flow.previous(canRead: false), .hook)
        flow.open(.roll)
        XCTAssertEqual(flow.previous(canRead: true), .tour, "Access was given, so its screen has nothing left to ask")
        flow.open(.unlock)
        XCTAssertEqual(flow.previous(canRead: true), .roll)
    }

    func testTheFirstMissionDecidesTheFirstTab() {
        var flow = OnboardingFlow()
        XCTAssertEqual(flow.startTab(isPro: false), .sort)
        flow.toggle(.getOrganized)
        flow.toggle(.relive)
        XCTAssertEqual(flow.missions, [.getOrganized, .relive])
        XCTAssertEqual(flow.startTab(isPro: false), .albums)
        flow.toggle(.getOrganized)
        XCTAssertEqual(flow.startTab(isPro: false), .home)
        flow.toggle(.relive)
        flow.toggle(.cleanUp)
        XCTAssertEqual(flow.startTab(isPro: true), .sort)
    }

    func testSearchOpensOnlyWithPro() {
        var flow = OnboardingFlow()
        flow.toggle(.findAnything)
        XCTAssertEqual(flow.startTab(isPro: false), .home)
        XCTAssertEqual(flow.startTab(isPro: true), .search)
    }

    func testTheTourEndsOnceEveryTabWasSeen() {
        var tour = TabTourProgress()
        XCTAssertEqual(tour.seen, [.home])
        XCTAssertEqual(tour.next, .search)
        tour.select(.you)
        XCTAssertEqual(tour.selected, .you)
        XCTAssertEqual(tour.next, .search)
        for tab in [AppTab.search, .sort] { tour.select(tab) }
        XCTAssertFalse(tour.hasSeenAll)
        tour.select(.albums)
        XCTAssertTrue(tour.hasSeenAll)
        XCTAssertNil(tour.next)
    }
}

final class PracticeRoundTests: XCTestCase {
    func testTheWholeRound() {
        var practice = PracticeRound(photoCount: 8)
        XCTAssertEqual(practice.task, .swipeUp)
        practice.swipeUp()
        XCTAssertEqual(practice.task, .trash)
        practice.trash()
        XCTAssertEqual(practice.task, .undo)
        XCTAssertTrue(practice.canUndo)
        XCTAssertEqual(practice.photo, 2)
        practice.undo()
        XCTAssertEqual(practice.photo, 1, "The trashed photo is back")
        XCTAssertFalse(practice.canUndo)
        XCTAssertEqual(practice.task, .favorite)
        practice.toggleFavorite()
        XCTAssertTrue(practice.isFavorite)
        practice.leave(completing: .favorite)
        XCTAssertFalse(practice.isFavorite)
        XCTAssertEqual(practice.task, .move)
        practice.leave(completing: .move)
        XCTAssertTrue(practice.isFinished)
        XCTAssertEqual(practice.photo, 3)
    }

    func testOnlyTheSwipeBeingTaughtMovesThePhoto() {
        var practice = PracticeRound(photoCount: 8)
        XCTAssertTrue(practice.allows(.vertical))
        XCTAssertFalse(practice.allows(.horizontal))
        practice.swipeUp()
        XCTAssertFalse(practice.allows(.vertical))
        XCTAssertTrue(practice.allows(.horizontal))
        practice.trash()
        XCTAssertTrue(practice.allows(.horizontal))
        practice.undo()
        XCTAssertFalse(practice.allows(.vertical))
        XCTAssertFalse(practice.allows(.horizontal))
    }

    func testUndoNeedsATrashedPhotoAndPhotosStartAgain() {
        var practice = PracticeRound(photoCount: 2)
        practice.undo()
        XCTAssertEqual(practice.task, .swipeUp)
        XCTAssertEqual(practice.photo, 0)
        practice.swipeUp()
        XCTAssertEqual(practice.photo, 1)
        XCTAssertEqual(practice.nextPhoto, 0)
        practice.trash()
        XCTAssertEqual(practice.photo, 0)
    }
}

final class RollSummaryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func testCountsAndTheOldestYear() {
        let summary = RollSummary(entries: [
            .init(isVideo: false, isScreenshot: false, date: Date(timeIntervalSince1970: 1_500_000_000)), // 2017
            .init(isVideo: false, isScreenshot: true, date: Date(timeIntervalSince1970: 1_700_000_000)),
            .init(isVideo: true, isScreenshot: false, date: nil),
            .init(isVideo: false, isScreenshot: false, date: Date(timeIntervalSince1970: -5)),
        ], albums: 4, calendar: calendar)
        XCTAssertEqual(summary.photos, 3)
        XCTAssertEqual(summary.videos, 1)
        XCTAssertEqual(summary.screenshots, 1)
        XCTAssertEqual(summary.albums, 4)
        XCTAssertEqual(summary.oldestYear, 2017)
        XCTAssertFalse(summary.isEmpty)
    }

    func testAnEmptyLibrary() {
        let summary = RollSummary(entries: [], albums: nil, calendar: calendar)
        XCTAssertTrue(summary.isEmpty)
        XCTAssertNil(summary.oldestYear)
    }
}

final class SampleImageTests: XCTestCase {
    func testEverySamplePhotoIsInTheApp() {
        for photo in SampleImage.allCases {
            XCTAssertNotNil(SampleImageLoader.decode(photo.rawValue, width: 100), "\(photo.rawValue) is missing or broken")
        }
    }

    func testTheWallShowsEachPhotoOnce() {
        XCTAssertEqual(SampleImage.roll.count, 24)
        XCTAssertEqual(Set(SampleImage.roll).count, 24)
    }
}
