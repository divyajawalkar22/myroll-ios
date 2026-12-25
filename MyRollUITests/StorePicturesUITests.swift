import XCTest

/// Takes the pictures for the App Store page, on the demo photos from `scripts/prepare_demo_photos.py`.
/// Runs only from `scripts/store-pictures.sh`. In a normal build every test here is skipped.
final class StorePicturesUITests: XCTestCase {
    private var app: XCUIApplication!

    /// The album of each photo, newest first. `nil` leaves a photo out of albums.
    /// It follows the photo list in docs/app-store/DEMO-PHOTOS.md.
    private static let plan: [String?] = [
        "Trips", "Food", "Trips", "Home", "Food", "Trips", "Pets", "Home", "Food", "Pets", "Trips", "Pets",
        "Trips", "Trips", "Food", "Trips", nil, nil, "Pets",
    ]

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STORE_PICTURES"] == "1", "Only for the App Store pictures")
        continueAfterFailure = false
    }

    private func open(_ tab: String, pro: Bool = true) {
        app = XCUIApplication()
        app.launchArguments = ["-testPro", pro ? "YES" : "NO", "-screenshotOnboardingSeen", "YES", "-screenshotTab", tab,
                               "-sortFilter", "All", "-sortOrder", "Newest first", "-lastSortedID", ""]
        app.launch()
        XCTAssertTrue(app.buttons["tab-\(tab)"].waitForExistence(timeout: 60))
    }

    private var media: XCUIElement { app.descendants(matching: .any)["sort-media"].firstMatch }

    /// "2 of 19" as numbers.
    private var position: [Int] {
        (media.value as? String ?? "").components(separatedBy: " of ").compactMap { Int($0) }
    }

    private func swipe(from start: CGVector, to end: CGVector) {
        app.coordinate(withNormalizedOffset: start).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: end))
    }

    /// `scripts/store_screenshots.py` finds the picture by this name.
    private func picture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "store-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // The tests run in name order, and the later ones need the albums from the first.

    func test1FillsTheAlbums() {
        executionTimeAllowance = 900
        open("sort")
        XCTAssertTrue(media.waitForExistence(timeout: 60))
        XCTAssertEqual(position.last, Self.plan.count, "Only the demo photos may be in the library")

        open("albums")
        for title in Set(Self.plan.compactMap { $0 }).sorted() {
            app.buttons["Create album"].firstMatch.tap()
            let name = app.alerts.textFields.firstMatch
            XCTAssertTrue(name.waitForExistence(timeout: 10))
            name.tap()
            name.typeText(title)
            app.alerts.buttons["Create"].tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch.waitForExistence(timeout: 15))
        }

        open("sort")
        for album in Self.plan {
            XCTAssertTrue(media.waitForExistence(timeout: 30))
            if let album {
                app.buttons["Move"].firstMatch.tap()
                let choice = app.buttons["pick-\(album)"].firstMatch
                XCTAssertTrue(choice.waitForExistence(timeout: 10))
                sleep(1)
                choice.tap()
                XCTAssertTrue(app.staticTexts["Move to album"].waitForNonExistence(timeout: 10))
            } else {
                swipe(from: CGVector(dx: 0.5, dy: 0.6), to: CGVector(dx: 0.5, dy: 0.3))
            }
            sleep(2)
        }
    }

    func test2Sort() {
        open("sort")
        XCTAssertTrue(media.waitForExistence(timeout: 30))
        app.buttons["Favorite"].firstMatch.tap()
        // The big heart and the message leave first.
        sleep(5)
        picture("sort")

        swipe(from: CGVector(dx: 0.5, dy: 0.6), to: CGVector(dx: 0.5, dy: 0.3))
        sleep(2)
        swipe(from: CGVector(dx: 0.7, dy: 0.5), to: CGVector(dx: 0.2, dy: 0.5))
        // Right away, so the word "Trashed" is still there.
        picture("trash")
        sleep(1)
        swipe(from: CGVector(dx: 0.3, dy: 0.5), to: CGVector(dx: 0.8, dy: 0.5))
        sleep(2)
        XCTAssertEqual(position.last, Self.plan.count, "The photo should be back")
    }

    func test3Editor() {
        open("sort")
        XCTAssertTrue(media.waitForExistence(timeout: 30))
        app.descendants(matching: .any)["sort-edit"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["editor-photo"].firstMatch.waitForExistence(timeout: 30))
        app.buttons["editor-filters"].tap()
        app.buttons["Vivid"].firstMatch.tap()
        sleep(3)
        picture("editor")
    }

    func test4Albums() {
        open("albums")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Trips'")).firstMatch.waitForExistence(timeout: 30))
        sleep(4)
        picture("albums")
    }

    func test5Search() {
        // A tag, so its chip shows above the timeline.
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

        open("search")
        XCTAssertTrue(app.buttons["search-calendar"].waitForExistence(timeout: 30))
        sleep(4)
        picture("search")
    }

    func test6Home() {
        open("home")
        XCTAssertTrue(app.staticTexts["Memories"].waitForExistence(timeout: 30))
        // The checks behind Clean up read every photo first.
        let similar = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Similar shots'")).firstMatch
        XCTAssertTrue(similar.waitForExistence(timeout: 90))
        sleep(3)
        picture("memories")
        app.swipeUp()
        sleep(2)
        picture("cleanup")
    }

    /// Not for the store page. Apple asks for a picture of the purchase itself.
    func test7ProPageForReview() {
        open("home", pro: false)
        let getPro = app.descendants(matching: .any)["get-pro"].firstMatch
        for _ in 1...6 where !(getPro.exists && getPro.isHittable) { app.swipeUp() }
        getPro.tap()
        XCTAssertTrue(app.buttons["pro-buy"].waitForExistence(timeout: 15))
        sleep(1)
        picture("pro-review")
    }
}
