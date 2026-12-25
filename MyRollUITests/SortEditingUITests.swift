import XCTest

/// Edits sample photos and videos and saves them. Runs after access was given, and before `SortUITests`.
final class SortEditingUITests: XCTestCase {
    private var app: XCUIApplication!

    private func openEditor(filter: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-testPro", "YES", "-screenshotOnboardingSeen", "YES", "-screenshotTab", "sort",
                                "-sortFilter", filter, "-sortOrder", "Oldest first", "-lastSortedID", ""]
        app.launch()
        XCTAssertTrue(media.waitForExistence(timeout: 30))
        app.descendants(matching: .any)["sort-edit"].firstMatch.tap()
    }

    private var media: XCUIElement { app.descendants(matching: .any)["sort-media"].firstMatch }

    /// How many items the list has, from "2 of 11".
    private var total: Int { (media.value as? String)?.components(separatedBy: " of ").last.flatMap { Int($0) } ?? 0 }

    private func picture(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "screen-editor-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitForTotal(_ expected: Int) {
        let deadline = Date().addingTimeInterval(30)
        while total != expected && Date() < deadline { usleep(300_000) }
        XCTAssertEqual(total, expected, "The edited copy should join the list")
    }

    func testEveryPhotoToolWorksAndACopyIsSaved() {
        openEditor(filter: "Photos")
        let photo = app.descendants(matching: .any)["editor-photo"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 30))
        let save = app.buttons["editor-save-copy"]
        XCTAssertFalse(save.isEnabled, "There is nothing to save yet")

        app.buttons["Enhance"].tap()
        XCTAssertTrue(save.isEnabled)
        app.buttons["editor-crop"].tap()
        app.buttons["1:1"].tap()
        picture("crop")
        app.buttons["editor-adjust"].tap()
        let slider = app.sliders["Brightness"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
        picture("adjust")
        app.buttons["editor-filters"].tap()
        // Noir is further along the row, outside the screen.
        app.buttons["Mono"].tap()
        picture("filters")
        app.buttons["editor-markup"].tap()
        app.buttons["Volt ink"].tap()
        let area = app.descendants(matching: .any)["editor-drawing"].firstMatch
        XCTAssertTrue(area.waitForExistence(timeout: 10))
        area.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.45))
            .press(forDuration: 0.05, thenDragTo: area.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.55)))
        picture("markup")

        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 60), "The editor should close once the copy is saved")
        waitForTotal(10)
        picture("saved")
    }

    func testClosingAsksBeforeThrowingChangesAway() {
        openEditor(filter: "Photos")
        let flip = app.buttons["Flip horizontally"]
        XCTAssertTrue(app.descendants(matching: .any)["editor-photo"].firstMatch.waitForExistence(timeout: 30))
        app.buttons["editor-crop"].tap()
        flip.tap()
        app.buttons["Close editor"].tap()
        XCTAssertTrue(app.buttons["Discard"].waitForExistence(timeout: 10))
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.buttons["editor-save-copy"].waitForNonExistence(timeout: 10))
    }

    func testAVideoIsMutedTurnedAndCopied() {
        openEditor(filter: "Videos")
        XCTAssertTrue(app.buttons["editor-video"].waitForExistence(timeout: 30))
        app.buttons["editor-mute"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rotate'")).firstMatch.tap()
        picture("video")
        let save = app.buttons["editor-save-copy"]
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 90), "The editor should close once the copy is saved")
        waitForTotal(3)
        picture("video-saved")
    }
}
