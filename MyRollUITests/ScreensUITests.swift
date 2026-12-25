import XCTest

/// Home, Search, Albums and You, on the sample photos that CI adds to the simulator.
final class ScreensUITests: XCTestCase {
    private var app: XCUIApplication!

    private func open(_ tab: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-testPro", "YES", "-screenshotOnboardingSeen", "YES", "-screenshotTab", tab]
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

    /// A simulator has no camera, so this checks the way in, the message and the way out.
    func testTheCameraOpensFromHomeAndCloses() {
        open("home")
        let camera = app.buttons["Open camera"], close = app.buttons["Close camera"]
        XCTAssertTrue(camera.waitForExistence(timeout: 15))
        camera.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        picture("camera")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))

        // The same with a swipe to the right, starting away from the edge.
        let title = app.staticTexts["myroll"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        let y = title.frame.midY / app.frame.height
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: y)))
        XCTAssertTrue(close.waitForExistence(timeout: 10), "Swiping right on Home should open the camera")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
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

        XCTAssertTrue(app.buttons["Previous month"].waitForNonExistence(timeout: 20), "The calendar should close")
        let field = app.textFields["search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        // A stalling simulator can open the keyboard late and close it again.
        if !app.keyboards.firstMatch.waitForExistence(timeout: 15) { field.tap() }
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
        // Another test may have added a tag, so this doesn't look at what the grid holds.
        XCTAssertTrue(app.buttons["you-tagged"].isSelected)
        picture("you-tagged")
        app.swipeRight()
        XCTAssertTrue(app.buttons["you-favorites"].isSelected, "Swiping right should go back to Favorites")
        XCTAssertTrue(app.staticTexts["No favorites yet"].waitForExistence(timeout: 10))
        app.buttons["Edit profile"].tap()
        XCTAssertTrue(app.buttons["Change photo"].waitForExistence(timeout: 10))
        picture("edit-profile")
    }

    /// Creates an album, moves three photos into it from Sort, and looks at it on Albums and Home.
    func testAnAlbumFillsUpFromSort() {
        open("albums")
        app.buttons["Create album"].tap()
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Trips")
        app.alerts.buttons["Create"].tap()
        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Trips'")).firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 15), "The new album should show up")

        app.terminate()
        app.launchArguments = ["-testPro", "YES", "-screenshotOnboardingSeen", "YES", "-screenshotTab", "sort", "-sortFilter", "Photos",
                               "-sortOrder", "Oldest first", "-lastSortedID", ""]
        app.launch()
        for _ in 1...3 {
            let move = app.buttons["Move"].firstMatch
            XCTAssertTrue(move.waitForExistence(timeout: 30))
            move.tap()
            XCTAssertTrue(app.staticTexts["Move to album"].waitForExistence(timeout: 10))
            // Not by its name alone: Sort has a "Trips" filter above the sheet too.
            let choice = app.buttons["pick-Trips"].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 10))
            sleep(1)
            choice.tap()
            XCTAssertTrue(app.staticTexts["Move to album"].waitForNonExistence(timeout: 10))
            sleep(2)
        }

        app.buttons["tab-albums"].tap()
        let full = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Trips' AND label CONTAINS '3 items'")).firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 15), "The album should hold the three photos")
        picture("albums-stack")
        full.tap()
        XCTAssertTrue(app.buttons["Sort this album"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Trips"].firstMatch.isHittable, "The album's name should be on screen")
        picture("album-open")
    }

    func testTagsAreAddedAndFound() {
        open("sort")
        let tag = app.buttons["Tag"].firstMatch
        XCTAssertTrue(tag.waitForExistence(timeout: 30))
        tag.tap()
        let field = app.textFields["New tag"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Beach")
        app.buttons["Add tag"].tap()
        XCTAssertTrue(app.buttons["Remove Beach"].waitForExistence(timeout: 10))
        picture("tags")
    }
}
