import XCTest

/// Used by CI: taps through the photo permission prompt like a user would,
/// so the screenshot step can show the app with a real photo library.
final class GrantPhotoAccessUITests: XCTestCase {
    private let allowLabels = ["Allow Full Access", "Allow Access to All Photos"]

    func testGrantPhotoAccess() {
        // The first test on a fresh simulator. Opening the app alone has taken 112 seconds there,
        // and the prompt below may take up to 90. The other tests keep the normal 2 minutes.
        executionTimeAllowance = 300

        let app = XCUIApplication()
        app.launchArguments += ["-screenshotOnboardingSeen", "YES"]
        app.launch()

        let allow = app.buttons["allow-photo-access"]
        XCTAssertTrue(allow.waitForExistence(timeout: 30), "Permission screen should be visible")
        XCTAssertEqual(allow.label, "Continue")
        XCTAssertFalse(app.buttons["photo-access-not-now"].exists, "Apple allows no way around its own prompt")
        allow.tap()

        // The prompt can take a while on a busy simulator. Never tap by position: a wrong tap refuses access for good.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        guard let button = waitForAllowButton(in: [springboard, app], timeout: 90) else {
            print("MYROLL-UITEST: SpringBoard tree:\n\(springboard.debugDescription)")
            return XCTFail("Apple's photo prompt did not appear")
        }
        // Its photo previews change the layout while they load.
        sleep(3)
        print("MYROLL-UITEST: tapping '\(button.label)'")
        button.tap()

        XCTAssertTrue(app.buttons["tab-home"].waitForExistence(timeout: 30), "App should show the tabs after access is granted")
    }

    private func waitForAllowButton(in apps: [XCUIApplication], timeout: TimeInterval) -> XCUIElement? {
        let predicate = NSPredicate(format: "label IN %@", allowLabels)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            for app in apps {
                let match = app.buttons.matching(predicate).firstMatch
                if match.waitForExistence(timeout: 2) { return match }
            }
        }
        return nil
    }
}
