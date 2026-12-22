import XCTest

/// Used by CI: taps through the photo permission prompt like a user would,
/// so the screenshot step can show the app with a real photo library.
final class GrantPhotoAccessUITests: XCTestCase {
    private let allowLabels = ["Allow Full Access", "Allow Access to All Photos"]

    func testGrantPhotoAccess() {
        let app = XCUIApplication()
        app.launchArguments += ["-screenshotOnboardingSeen", "YES"]
        app.launch()

        let allow = app.buttons["allow-photo-access"]
        XCTAssertTrue(allow.waitForExistence(timeout: 15), "Permission screen should be visible")
        XCTAssertEqual(allow.label, "Continue")
        XCTAssertFalse(app.buttons["photo-access-not-now"].exists, "Apple allows no way around its own prompt")
        allow.tap()

        // Let the prompt appear and finish loading its photo previews (they change the layout).
        sleep(8)

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if let button = findAllowButton(in: [app, springboard]) {
            print("MYROLL-UITEST: tapping '\(button.label)' found by label")
            button.tap()
        } else {
            print("MYROLL-UITEST: Allow button not found by label. App tree:\n\(app.debugDescription)")
            print("MYROLL-UITEST: SpringBoard tree:\n\(springboard.debugDescription)")
            // "Allow Full Access" is the middle of three buttons, about 80% down the screen.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.80)).tap()
        }

        XCTAssertTrue(app.buttons["tab-home"].waitForExistence(timeout: 15), "App should show the tabs after access is granted")
    }

    private func findAllowButton(in apps: [XCUIApplication]) -> XCUIElement? {
        let predicate = NSPredicate(format: "label IN %@", allowLabels)
        for app in apps {
            let match = app.descendants(matching: .button).matching(predicate).firstMatch
            if match.exists { return match }
        }
        return nil
    }
}
