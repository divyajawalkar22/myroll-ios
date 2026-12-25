import XCTest

/// Sorting with real swipes, on the sample photos that CI adds to the simulator.
final class SortUITests: XCTestCase {
    private var app: XCUIApplication!

    private func open(filter: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-testPro", "YES", "-screenshotOnboardingSeen", "YES", "-screenshotTab", "sort",
                                "-sortFilter", filter, "-sortOrder", "Newest first", "-lastSortedID", ""]
        app.launch()
        XCTAssertTrue(media.waitForExistence(timeout: 30))
    }

    private var media: XCUIElement { app.descendants(matching: .any)["sort-media"].firstMatch }

    /// "2 of 11" as numbers.
    private var position: [Int] {
        (media.value as? String ?? "").components(separatedBy: " of ").compactMap { Int($0) }
    }

    private func swipe(from start: CGVector, to end: CGVector) {
        app.coordinate(withNormalizedOffset: start).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: end))
    }

    private func waitForPosition(_ expected: [Int], _ message: String) {
        let deadline = Date().addingTimeInterval(8)
        while position != expected && Date() < deadline { usleep(200_000) }
        XCTAssertEqual(position, expected, message)
    }

    private func picture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSwipingBrowsesTrashesAndUndoes() {
        open(filter: "All")
        let total = position.last ?? 0
        XCTAssertGreaterThan(total, 3)
        let first = position.first ?? 0

        swipe(from: CGVector(dx: 0.5, dy: 0.6), to: CGVector(dx: 0.5, dy: 0.3))
        waitForPosition([first + 1, total], "Swiping up should show the next item")

        swipe(from: CGVector(dx: 0.7, dy: 0.5), to: CGVector(dx: 0.2, dy: 0.5))
        waitForPosition([first + 1, total - 1], "Swiping left should trash the item")
        picture("sort-after-trash")

        swipe(from: CGVector(dx: 0.3, dy: 0.5), to: CGVector(dx: 0.8, dy: 0.5))
        waitForPosition([first + 1, total], "Swiping right should bring it back")

        swipe(from: CGVector(dx: 0.5, dy: 0.3), to: CGVector(dx: 0.5, dy: 0.6))
        waitForPosition([first, total], "Swiping down should show the previous item")
    }

    func testCaptionOpensTheDetails() {
        open(filter: "Photos")
        app.descendants(matching: .any)["sort-caption"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Details"].waitForExistence(timeout: 10))
        sleep(1)
        picture("sort-details")
    }

    func testTappingAVideoPlaysIt() {
        open(filter: "Videos")
        media.tap()
        XCTAssertTrue(app.descendants(matching: .any)["video-position"].firstMatch.waitForExistence(timeout: 15))
        // The sample video lasts 3 seconds, so this may already show the end. The picture tells.
        media.tap()
        XCTAssertTrue(app.activityIndicators.firstMatch.waitForNonExistence(timeout: 5), "The spinner should leave once the video plays")
        picture("sort-video")
    }

    func testEveryPhotoGetsASize() {
        open(filter: "All")
        app.terminate()
        app.launchArguments = app.launchArguments.map { $0 == "Newest first" ? "Largest first" : $0 }
        app.launch()
        XCTAssertTrue(media.waitForExistence(timeout: 60), "The list should appear once sizes are read")
        picture("sort-largest")
    }
}
