import XCTest

/// What stays free, what is locked, and buying. Runs last, because buying turns the test Pro on.
final class WithoutProUITests: XCTestCase {
    private var app: XCUIApplication!

    private func open(_ tab: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-testPro", "NO", "-screenshotOnboardingSeen", "YES", "-screenshotTab", tab,
                                "-sortFilter", "Photos", "-sortOrder", "Newest first"]
        app.launch()
        XCTAssertTrue(app.buttons["tab-\(tab)"].waitForExistence(timeout: 30))
    }

    private func picture(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "screen-pro-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private var buy: XCUIElement { app.buttons["pro-buy"] }

    func testLockedFeaturesExplainProAndFavoritesStayFree() {
        open("sort")
        let favorite = app.buttons["Favorite"].firstMatch
        XCTAssertTrue(favorite.waitForExistence(timeout: 30))
        favorite.tap()
        XCTAssertFalse(buy.waitForExistence(timeout: 2), "Favorites are free")
        favorite.tap()

        app.buttons["Tag"].firstMatch.tap()
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
        picture("lock")
        app.buttons["Not now"].tap()
        XCTAssertTrue(buy.waitForNonExistence(timeout: 10))

        app.buttons["tab-search"].tap()
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
        app.buttons["Not now"].tap()
        XCTAssertTrue(app.buttons["tab-sort"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["tab-sort"].isSelected, "A locked tab doesn't open")
    }

    func testAnEmptyLockedAlbumShowsPro() throws {
        open("albums")
        let tile = app.buttons["locked-album"]
        try XCTSkipUnless(tile.waitForExistence(timeout: 15), "Without any album there is no Locked tile")
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        tile.tap()
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
        picture("locked")
        app.buttons["Not now"].tap()
        XCTAssertTrue(buy.waitForNonExistence(timeout: 10))
    }

    func testTheProPageShowsRestoreAndBuyingUnlocks() {
        open("home")
        let card = app.buttons["get-pro"]
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        for _ in 0..<4 where !card.isHittable { app.swipeUp() }
        card.tap()
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Restore"].isHittable, "Apple requires a Restore button")
        let screen = app.windows.firstMatch.frame
        for button in [app.buttons["pro-close"], app.buttons["Restore"], buy] {
            XCTAssertTrue(screen.contains(button.frame), "\(button) should be fully on screen")
        }
        picture("page")
        app.buttons["What’s inside"].tap()
        XCTAssertTrue(app.staticTexts["Free vs Pro"].waitForExistence(timeout: 10))
        picture("details")

        buy.tap()
        XCTAssertTrue(app.staticTexts["You’re Pro."].waitForExistence(timeout: 30))
        picture("unlocked")
        app.buttons["Let’s roll"].tap()
        app.buttons["tab-search"].tap()
        XCTAssertTrue(app.buttons["tab-search"].isSelected)
    }
}
