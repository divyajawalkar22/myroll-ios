import XCTest

/// Walks through the whole onboarding and keeps a picture of every step.
/// Runs after `GrantPhotoAccessUITests`, so iOS has already given access and shows no prompt of its own.
final class OnboardingUITests: XCTestCase {
    private var app: XCUIApplication!

    private func open(access: String) {
        continueAfterFailure = false
        executionTimeAllowance = 300
        app = XCUIApplication()
        // `onboardingStill` stops the endless animations, which the test would otherwise wait for.
        app.launchArguments += ["-testPro", "NO", "-screenshotOnboardingSeen", "NO", "-onboardingStill", "YES", "-screenshotAccess", access]
        app.launch()
    }

    private func picture(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "screen-onboarding-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Waits for a button that can be tapped now, then taps it.
    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20), "\(id) is missing", file: file, line: line)
        let ready = expectation(for: NSPredicate(format: "isHittable == true AND isEnabled == true"), evaluatedWith: button)
        wait(for: [ready], timeout: 20)
        button.tap()
    }

    private func waitForHint(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let hint = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'practice-hint' AND label == %@", text)).firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 20), "The practice round should say \(text)", file: file, line: line)
        // The photo of the last task may still be on its way.
        sleep(1)
    }

    private func drag(from start: CGVector, to end: CGVector) {
        app.coordinate(withNormalizedOffset: start).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: end))
    }

    func testTheWholeOnboarding() {
        open(access: "ask")
        XCTAssertTrue(app.buttons["onboarding-start"].waitForExistence(timeout: 60))
        picture("1-hook")
        tap("onboarding-start")

        let missionContinue = app.buttons["mission-continue"]
        XCTAssertTrue(missionContinue.waitForExistence(timeout: 20))
        XCTAssertFalse(missionContinue.isEnabled, "Nothing is picked yet")
        tap("mission-findAnything")
        tap("mission-relive")
        picture("2-mission")
        tap("mission-continue")

        waitForHint("Swipe up")
        picture("3a-practice-swipe-up")
        drag(from: CGVector(dx: 0.4, dy: 0.65), to: CGVector(dx: 0.4, dy: 0.25))
        waitForHint("Swipe left to trash")
        picture("3b-practice-trash")
        drag(from: CGVector(dx: 0.75, dy: 0.4), to: CGVector(dx: 0.15, dy: 0.4))
        waitForHint("Swipe right to undo")
        picture("3c-practice-undo")
        drag(from: CGVector(dx: 0.25, dy: 0.4), to: CGVector(dx: 0.8, dy: 0.4))
        waitForHint("Tap Favorite")
        picture("3d-practice-favorite")
        tap("practice-favorite")
        waitForHint("Tap Move, pick an album")
        tap("practice-move")
        XCTAssertTrue(app.buttons["practice-album-Trips"].waitForExistence(timeout: 10))
        picture("3e-practice-move")
        tap("practice-album-Trips")
        XCTAssertTrue(app.buttons["practice-continue"].waitForExistence(timeout: 20))
        picture("3f-practice-done")
        tap("practice-continue")

        XCTAssertTrue(app.buttons["tour-home"].waitForExistence(timeout: 20))
        picture("4a-tour-home")
        XCTAssertFalse(app.buttons["tour-continue"].exists, "Every tab comes first")
        for (letter, tab) in zip(["b", "c", "d", "e"], ["search", "sort", "albums", "you"]) {
            tap("tour-\(tab)")
            picture("4\(letter)-tour-\(tab)")
        }
        tap("tour-continue")

        let ask = app.buttons["allow-photo-access"]
        XCTAssertTrue(ask.waitForExistence(timeout: 20))
        XCTAssertEqual(ask.label, "Continue")
        XCTAssertFalse(app.buttons["photo-access-not-now"].exists, "Apple allows no way around its own prompt")
        picture("5-access")
        tap("allow-photo-access")

        XCTAssertTrue(app.buttons["roll-continue"].waitForExistence(timeout: 60))
        picture("6-roll")
        tap("roll-continue")

        XCTAssertTrue(app.buttons["pro-buy"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["pro-close"].exists)
        picture("7-pro")
        let screen = app.windows.firstMatch.frame
        for button in [app.buttons["Restore"], app.buttons["pro-buy"], app.buttons["pro-continue-free"]] {
            XCTAssertTrue(screen.contains(button.frame), "\(button) should be fully on screen")
        }
        tap("pro-continue-free")

        // "Find anything" was picked first, but Search is Pro.
        let home = app.buttons["tab-home"]
        XCTAssertTrue(home.waitForExistence(timeout: 30))
        XCTAssertTrue(home.isSelected)
    }

    func testRefusedAccessLeadsToSettingsOrNotNow() {
        open(access: "denied")
        tap("onboarding-start")
        tap("mission-getOrganized")
        tap("mission-continue")
        // Every screen has its own Skip, so the last screen has to be gone before the next tap.
        XCTAssertTrue(element("practice-photo").waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["mission-continue"].waitForNonExistence(timeout: 10))
        tap("onboarding-skip")
        XCTAssertTrue(app.buttons["tour-home"].waitForExistence(timeout: 20))
        XCTAssertTrue(element("practice-photo").waitForNonExistence(timeout: 10))
        tap("onboarding-skip")
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["allow-photo-access"].exists)
        picture("5b-access-refused")
        tap("photo-access-not-now")
        let albums = app.buttons["tab-albums"]
        XCTAssertTrue(albums.waitForExistence(timeout: 30))
        XCTAssertTrue(albums.isSelected)
    }
}
