import XCTest

/// Home, Search, Albums and You, on the sample photos that CI adds to the simulator.
final class ScreensUITests: XCTestCase {
    private var app: XCUIApplication!

    private func open(_ tab: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-screenshotOnboardingSeen", "YES", "-screenshotTab", tab]
        app.launch()
        XCTAssertTrue(app.buttons["tab-\(tab)"].waitForExistence(timeout: 30))
    }

    private func picture(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "screen-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testHomeShowsItsSectionsAndOpensToday() {
        open("home")
        XCTAssertTrue(app.staticTexts["Memories"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["THIS WEEK"].exists)
        app.swipeUp()
        picture("home-lower")
        app.swipeDown()
        app.swipeDown()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Today'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
    }

    func testSearchHasACalendarAndFindsFiles() {
        open("search")
        let calendar = app.buttons["search-calendar"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 15))
        calendar.tap()
        XCTAssertTrue(app.buttons["Previous month"].waitForExistence(timeout: 10))
        picture("search-calendar")
        // A tap above the sheet closes it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()

        let field = app.textFields["search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("IMG")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'PHOTOS'")).firstMatch.waitForExistence(timeout: 20))
        picture("search-results")
    }

    func testAlbumsShowsPhotosByMonth() {
        open("albums")
        let photos = app.buttons["albums-photos"]
        XCTAssertTrue(photos.waitForExistence(timeout: 10))
        photos.tap()
        XCTAssertTrue(photos.isSelected)
        picture("albums-photos")
    }

    func testYouSwitchesBetweenItsGrids() {
        open("you")
        app.buttons["you-tagged"].tap()
        XCTAssertTrue(app.staticTexts["No tags yet"].waitForExistence(timeout: 10))
        app.swipeRight()
        XCTAssertTrue(app.staticTexts["No favorites yet"].waitForExistence(timeout: 10))
        app.buttons["Edit profile"].tap()
        XCTAssertTrue(app.buttons["Change photo"].waitForExistence(timeout: 10))
        picture("edit-profile")
    }
}
