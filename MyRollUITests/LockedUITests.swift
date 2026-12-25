import XCTest

/// Locks and unlocks a sample photo through Apple's real Photos library and its real delete question.
/// Face ID can't be tested here, so `-testUnlock` gives its answer (simulator Debug builds only).
final class LockedUITests: XCTestCase {
    private var app: XCUIApplication!

    private func open(_ tab: String, unlock: String = "YES") {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-testPro", "YES", "-testUnlock", unlock, "-lockedExplained", "NO", "-screenshotOnboardingSeen", "YES",
                               "-screenshotTab", tab, "-sortFilter", "Photos", "-sortOrder", "Newest first", "-lastSortedID", ""]
        app.launch()
        XCTAssertTrue(app.buttons["tab-\(tab)"].waitForExistence(timeout: 30))
    }

    private func picture(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "screen-locked-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func chooseLocked() {
        let move = app.buttons["Move"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 30))
        move.tap()
        let choice = app.buttons["pick-locked"]
        XCTAssertTrue(choice.waitForExistence(timeout: 10))
        for _ in 0..<4 where !choice.isHittable { app.swipeUp() }
        picture("choice")
        choice.tap()
        let agree = app.buttons["locked-agree"]
        XCTAssertTrue(agree.waitForExistence(timeout: 10), "The first lock explains what could cost the photos")
        picture("explanation")
        agree.tap()
    }

    /// iOS shows its question in MyRoll or above it, depending on the version.
    private func answer(_ labels: [String]) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            for place in [springboard, app!] {
                let button = place.alerts.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
                if button.waitForExistence(timeout: 2) {
                    sleep(1)
                    button.tap()
                    return
                }
            }
        }
        print("MYROLL-UITEST: SpringBoard tree:\n\(springboard.debugDescription)")
        XCTFail("iOS didn't ask about deleting")
    }

    func testRefusingTheDeleteLocksNothing() {
        open("sort")
        chooseLocked()
        answer(["Don’t Allow", "Don't Allow", "Cancel"])
        XCTAssertTrue(app.staticTexts["Not locked. Your original stays in Photos."].waitForExistence(timeout: 20))
        app.buttons["tab-albums"].tap()
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label == 'Locked photo'")).firstMatch.exists)
    }

    func testAPhotoGoesIntoLockedAndComesBack() {
        open("sort")
        chooseLocked()
        answer(["Delete"])
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Locked. Photos keeps'")).firstMatch.waitForExistence(timeout: 30))

        // The next launch finds it again, and a refused Face ID shows nothing.
        app.terminate()
        open("albums", unlock: "NO")
        var tile = app.buttons["locked-album"]
        XCTAssertTrue(tile.waitForExistence(timeout: 20))
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        picture("tile")
        tile.tap()
        XCTAssertFalse(app.buttons["Back to albums"].waitForExistence(timeout: 3))

        app.terminate()
        open("albums")
        tile = app.buttons["locked-album"]
        XCTAssertTrue(tile.waitForExistence(timeout: 20))
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        tile.tap()
        let photo = app.buttons["Locked photo"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 15))
        picture("open")

        // Leaving MyRoll locks it again.
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(app.buttons["Back to albums"].waitForNonExistence(timeout: 15))
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        tile.tap()

        XCTAssertTrue(photo.waitForExistence(timeout: 15))
        photo.tap()
        let unlock = app.buttons["locked-unlock"].firstMatch
        XCTAssertTrue(unlock.waitForExistence(timeout: 10))
        picture("viewer")
        unlock.tap()
        XCTAssertTrue(app.staticTexts["Nothing locked yet"].waitForExistence(timeout: 60), "Unlocking is confirmed before the private copy goes")
        XCTAssertTrue(app.staticTexts["Unlocked 1 item"].waitForExistence(timeout: 5))
        picture("empty")
    }
}
