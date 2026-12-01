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

        // The iOS permission alert is shown by SpringBoard. iOS 18 may ask twice.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let labels = ["Allow Full Access", "Allow Access to All Photos", "Allow"]
        for _ in 0..<3 {
            guard let button = labels.lazy.map({ springboard.buttons[$0] }).first(where: { $0.waitForExistence(timeout: 3) }) else {
                break
            }
            button.tap()
        }

        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15), "App should show the tabs after access is granted")
    }
}
