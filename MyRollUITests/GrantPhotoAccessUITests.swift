import XCTest

/// Used by CI: taps through the photo permission prompt like a user would,
/// so the screenshot step can show the app with a real photo library.
final class GrantPhotoAccessUITests: XCTestCase {
    func testGrantPhotoAccess() {
        let app = XCUIApplication()
        app.launchArguments += ["-screenshotOnboardingSeen", "YES"]
        app.launch()

        let allow = app.buttons["Allow photo access"]
        if allow.waitForExistence(timeout: 15) {
            allow.tap()
        }

        if !tapAllowFullAccessByLabel() {
            // On recent iOS the photo prompt is not exposed to SpringBoard's accessibility tree.
            // "Allow Full Access" is the middle of three buttons, about 80% down the screen.
            sleep(4)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.80)).tap()
        }

        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15), "App should show the tabs after access is granted")
    }

    private func tapAllowFullAccessByLabel() -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow Full Access", "Allow Access to All Photos"] {
            let button = springboard.buttons[label]
            if button.waitForExistence(timeout: 3) {
                button.tap()
                return true
            }
        }
        return false
    }
}
