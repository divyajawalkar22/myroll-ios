import XCTest
@testable import MyRoll

final class ViewerSwipeTests: XCTestCase {
    private let width: CGFloat = 400
    private let all = ViewerSwipe.Limits(hasNext: true, hasPrevious: true, canTrash: true, canUndo: true, canRefresh: true)

    private func outcome(_ x: CGFloat, _ y: CGFloat, from startX: CGFloat = 200, limits: ViewerSwipe.Limits? = nil) -> ViewerSwipe.Outcome {
        ViewerSwipe.outcome(of: CGSize(width: x, height: y), startX: startX, width: width, limits: limits ?? all)
    }

    func testTrashNeedsAClearSidewaysSwipePastAQuarter() {
        XCTAssertEqual(outcome(-104, 0), .trash)
        XCTAssertEqual(outcome(-103, 0), .none)
        XCTAssertEqual(outcome(-110, 100), .none, "A diagonal swipe must never trash")
        XCTAssertEqual(outcome(-200, 0, limits: .init(canTrash: false)), .none)
    }

    func testUndoIgnoresTheEdgesOfTheScreen() {
        XCTAssertEqual(outcome(150, 0), .undo)
        XCTAssertEqual(outcome(150, 0, from: 20), .none)
        XCTAssertEqual(outcome(150, 0, limits: .init(canUndo: false)), .none)
    }

    func testVerticalSwipesTurnThePage() {
        XCTAssertEqual(outcome(0, -27), .next)
        XCTAssertEqual(outcome(0, 27), .previous)
        XCTAssertEqual(outcome(0, -20), .none)
        XCTAssertEqual(outcome(0, -300, limits: .init(hasNext: false)), .none)
    }

    func testPullingDownRefreshesOnlyOnTheFirstItem() {
        XCTAssertEqual(outcome(0, 150), .previous)
        let first = ViewerSwipe.Limits(hasPrevious: false, canRefresh: true)
        XCTAssertEqual(outcome(0, 150, limits: first), .refresh)
        XCTAssertEqual(outcome(0, 100, limits: first), .none)
    }

    func testThePhotoOnlyFollowsSwipesThatDoSomething() {
        let size = CGSize(width: width, height: 800)
        func pose(_ x: CGFloat, _ y: CGFloat, _ limits: ViewerSwipe.Limits) -> ViewerSwipe.Pose {
            ViewerSwipe.pose(of: CGSize(width: x, height: y), startX: 200, size: size, limits: limits)
        }
        XCTAssertLessThan(pose(-200, 0, all).x, -150)
        XCTAssertGreaterThan(pose(-200, 0, .init(canTrash: false)).x, -40)
        XCTAssertEqual(pose(0, -300, all).y, -300)
        XCTAssertEqual(pose(0, -800, .init(hasNext: false)).y, -56, accuracy: 0.01)
    }
}

final class ViewerZoomTests: XCTestCase {
    func testScaleStaysBetweenOneAndEight() {
        XCTAssertEqual(ViewerZoom.scale(0.4), 1)
        XCTAssertEqual(ViewerZoom.scale(20), 8)
    }

    func testTheSpotUnderTheFingersStaysThere() {
        let focus = CGPoint(x: 100, y: -50)
        let offset = ViewerZoom.offset(.zero, from: 1, to: 3, focus: focus)
        // A point of the picture at `focus` is drawn at focus * scale + offset.
        XCTAssertEqual(focus.x * 3 + offset.width, focus.x, accuracy: 0.001)
        XCTAssertEqual(focus.y * 3 + offset.height, focus.y, accuracy: 0.001)
    }

    func testAPhotoWithBlackBarsStaysCenteredUntilItFillsTheScreen() {
        let screen = CGSize(width: 400, height: 800), landscape = CGSize(width: 4000, height: 2000)
        let far = CGSize(width: 900, height: 900)
        XCTAssertEqual(ViewerZoom.clamped(far, scale: 2, content: landscape, in: screen), CGSize(width: 200, height: 0))
        XCTAssertEqual(ViewerZoom.clamped(far, scale: 1, content: landscape, in: screen), .zero)
    }
}

final class UndoHistoryTests: XCTestCase {
    func testKeepsTheLastTenAndGivesBackTheNewestFirst() {
        var history = UndoHistory<Int>()
        XCTAssertNil(history.takeLast())
        for change in 1...12 { history.add(change) }
        XCTAssertEqual(history.changes, Array(3...12))
        XCTAssertEqual(history.takeLast(), 12)
        XCTAssertEqual(history.takeLast(), 11)
        XCTAssertEqual(history.changes.count, 8)
    }
}

final class SizeOrderTests: XCTestCase {
    private let sizes: [String: Int64] = ["small": 10, "big": 900, "same-a": 50, "same-b": 50]

    private func ordered(largestFirst: Bool) -> [String] {
        SizeOrder.apply(["cloud", "same-a", "small", "big", "same-b"], largestFirst: largestFirst) { sizes[$0] }
    }

    func testOrdersBySizeAndKeepsUnknownSizesLast() {
        XCTAssertEqual(ordered(largestFirst: true), ["big", "same-a", "same-b", "small", "cloud"])
        XCTAssertEqual(ordered(largestFirst: false), ["small", "same-a", "same-b", "big", "cloud"])
    }
}

final class SessionRecapTests: XCTestCase {
    func testOnlyARealSessionEarnsARecap() {
        XCTAssertFalse(SessionRecap(seen: 500).isWorthShowing)
        XCTAssertFalse(SessionRecap(seen: 29, trashed: 2, moved: 2).isWorthShowing)
        XCTAssertFalse(SessionRecap(seen: 30, trashed: 1).isWorthShowing)
        XCTAssertTrue(SessionRecap(seen: 30, trashed: 1, moved: 1).isWorthShowing)
        XCTAssertTrue(SessionRecap(seen: 5, trashed: 3, moved: 2).isWorthShowing)
    }
}

final class VideoLineTests: XCTestCase {
    func testFractionStartsAndEndsWithTheLine() {
        XCTAssertEqual(VideoLine.fraction(x: 5, width: 400), 0)
        XCTAssertEqual(VideoLine.fraction(x: 200, width: 400), 0.5, accuracy: 0.001)
        XCTAssertEqual(VideoLine.fraction(x: 395, width: 400), 1)
        XCTAssertEqual(VideoLine.fraction(x: 10, width: 30), 0)
    }

    func testPreviewKeepsTheShapeAndStaysOnScreen() {
        XCTAssertEqual(VideoLine.previewSize(of: CGSize(width: 1920, height: 1080)).height, 99, accuracy: 0.01)
        XCTAssertEqual(VideoLine.previewSize(of: CGSize(width: 1080, height: 1920)).width, 99, accuracy: 0.01)
        XCTAssertEqual(VideoLine.previewX(fraction: 0, previewWidth: 176, width: 400), 12)
        XCTAssertEqual(VideoLine.previewX(fraction: 1, previewWidth: 176, width: 400), 212)
    }

    func testLongVideosDontNeedMorePreviewsOrUpdates() {
        XCTAssertEqual(VideoLine.previewStep(duration: 5), 0.2)
        XCTAssertEqual(VideoLine.previewStep(duration: 3600), 30)
        XCTAssertEqual(VideoLine.tick(duration: 3600), 0.25)
        XCTAssertEqual(VideoLine.tick(duration: 2), 1.0 / 60, accuracy: 0.0001)
    }
}

final class TakenDateTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 18) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: 45))!
    }

    private func taken(_ date: Date?) -> TakenDate? {
        TakenDate(date, now: self.date(2026, 12, 23, 1), calendar: calendar, locale: Locale(identifier: "en_GB"))
    }

    func testDaysAreNamedByTheCalendarNotByHours() {
        XCTAssertEqual(taken(date(2026, 12, 23, 0))?.day, "Today")
        XCTAssertEqual(taken(date(2026, 12, 22, 23))?.day, "Yesterday")
        XCTAssertEqual(taken(date(2026, 12, 21))?.day.contains("21 Dec"), true)
        XCTAssertNil(taken(nil))
    }

    func testAgoStartsAfterTwoMonths() {
        XCTAssertNil(taken(date(2026, 10, 24))?.ago)
        XCTAssertEqual(taken(date(2026, 10, 23))?.ago, "2 months ago")
        XCTAssertEqual(taken(date(2025, 12, 23))?.ago, "A year ago")
        XCTAssertEqual(taken(date(2023, 1, 5))?.ago, "3 years ago")
        XCTAssertEqual(taken(date(2023, 1, 5))?.time, "18:45")
    }
}
