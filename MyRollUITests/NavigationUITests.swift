import XCTest

/// Runs after `GrantPhotoAccessUITests` (tests run in name order), so the app can already see photos.
final class NavigationUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-testPro", "YES", "-screenshotOnboardingSeen", "YES", "-screenshotTab", "sort"]
        app.launch()
        XCTAssertTrue(app.buttons["tab-sort"].waitForExistence(timeout: 30))
    }

    func testEveryTabOpens() {
        for tab in ["home", "search", "albums", "you", "sort"] {
            let button = app.buttons["tab-\(tab)"]
            button.tap()
            XCTAssertTrue(button.isSelected, "\(tab) should be the open tab")
        }
    }

    func testSlidingAlongTheBarOpensTabs() {
        let home = app.buttons["tab-home"]
        home.tap()
        home.press(forDuration: 0.05, thenDragTo: app.buttons["tab-albums"])
        XCTAssertTrue(app.buttons["tab-albums"].isSelected, "The tab under the finger should open")
        XCTAssertFalse(home.isSelected)
    }

    func testHoldingSortOffersShortcutsAndTappingAgainShuffles() {
        app.buttons["tab-sort"].press(forDuration: 1)
        let videos = app.buttons["sort-shortcut-videos"]
        XCTAssertTrue(videos.waitForExistence(timeout: 5), "Holding Sort should open the shortcuts")
        videos.tap()
        waitForLabel("Videos", of: app.buttons["sort-filter"])

        app.buttons["tab-sort"].tap()
        waitForLabel("Shuffle", of: app.buttons["sort-order"])
    }

    /// After refusing access, the user can look around and still reach Settings.
    func testAppStaysUsableWithoutPhotoAccess() {
        app.terminate()
        app.launchArguments += ["-screenshotAccess", "denied"]
        app.launch()
        let notNow = app.buttons["photo-access-not-now"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 30))
        notNow.tap()
        XCTAssertTrue(app.staticTexts["Photo access is off"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Open Settings"].firstMatch.exists)
        app.buttons["tab-you"].tap()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
    }

    private func waitForLabel(_ text: String, of element: XCUIElement) {
        let found = expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: element)
        wait(for: [found], timeout: 10)
    }
}
