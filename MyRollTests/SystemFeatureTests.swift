import XCTest
@testable import MyRoll

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

private func emptyDefaults(_ name: String) -> UserDefaults {
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

// MARK: - Trash shared with widgets

final class SharedTrashTests: XCTestCase {
    private var app: UserDefaults!
    private var shared: UserDefaults!

    override func setUp() {
        app = emptyDefaults("SharedTrashTests.app")
        shared = emptyDefaults("SharedTrashTests.shared")
    }

    override func tearDown() {
        app.removePersistentDomain(forName: "SharedTrashTests.app")
        shared.removePersistentDomain(forName: "SharedTrashTests.shared")
    }

    func testTrashFromBeforeWidgetsIsKeptAndShared() throws {
        let saved = ["a": Date(timeIntervalSince1970: 100), "b": Date(timeIntervalSince1970: 200)]
        app.set(try JSONEncoder().encode(saved), forKey: "myroll.trash.v1")
        XCTAssertNil(AppGroup.trashedIDs(in: shared), "Widgets must know that Trash hasn't been shared yet")

        XCTAssertEqual(TrashLedger(defaults: app, shared: shared).entries, saved)
        XCTAssertEqual(AppGroup.trashedIDs(in: shared), ["a", "b"])
        XCTAssertEqual(TrashLedger(defaults: app).entries, saved, "The app's own copy must stay")
    }

    func testEveryChangeReachesWidgets() {
        var trash = TrashLedger(defaults: app, shared: shared)
        XCTAssertEqual(AppGroup.trashedIDs(in: shared), [], "An empty Trash is known, not missing")
        trash.add(["a", "b"])
        trash.remove(["a"])
        XCTAssertEqual(AppGroup.trashedIDs(in: shared), ["b"])
        trash.remap(["b": "new-b"])
        XCTAssertEqual(AppGroup.trashedIDs(in: shared), ["new-b"])
    }

    func testTrashSurvivesALostAppGroup() {
        var trash = TrashLedger(defaults: app, shared: shared)
        trash.add(["a"])
        shared.removePersistentDomain(forName: "SharedTrashTests.shared")
        XCTAssertTrue(TrashLedger(defaults: app, shared: nil).contains("a"))
        XCTAssertTrue(TrashLedger(defaults: app, shared: shared).contains("a"))
        XCTAssertEqual(AppGroup.trashedIDs(in: shared), ["a"])
    }
}

// MARK: - Widgets

final class WidgetRulesTests: XCTestCase {
    private func makeRules(_ today: Date) -> WidgetRules {
        WidgetRules(today: today, calendar: utc, locale: Locale(identifier: "en_GB"))
    }

    func testLabelsMatchAndroid() {
        let rules = makeRules(day(2026, 12, 25))
        XCTAssertEqual(rules.anniversaryLabel(day(2025, 12, 25)), "A YEAR AGO TODAY")
        XCTAssertEqual(rules.anniversaryLabel(day(2021, 12, 25)), "5 YEARS AGO TODAY")
        XCTAssertEqual(rules.monthLabel(day(2024, 3, 2)), "FROM MARCH 2024")
        XCTAssertEqual(rules.title(album: " Trips ", day(2024, 3, 2)), "Trips, 2024")
        XCTAssertEqual(rules.title(album: "", day(2024, 3, 2)), "2024")
    }

    func testLooksAtTheSameDayInPastYearsOnly() {
        let ranges = makeRules(day(2026, 12, 25)).pastRanges
        XCTAssertEqual(ranges.count, 25)
        XCTAssertEqual(ranges[0].start, day(2025, 12, 25, 0))
        XCTAssertEqual(ranges[0].end, day(2025, 12, 26, 0))
        XCTAssertFalse(ranges.contains { $0.contains(day(2026, 12, 25)) })
        XCTAssertEqual(makeRules(day(2024, 2, 29)).pastRanges[0].start, day(2023, 2, 28, 0), "29 February uses the 28th in other years")
    }

    func testYearsAreNewestFirstAndStayTheSameAllDay() {
        let items = (1...6).map { WidgetRules.Item(id: "\($0)", date: day(2020 + ($0 % 3), 12, 25)) }
        let morning = makeRules(day(2026, 12, 25, 7)).years(items), evening = makeRules(day(2026, 12, 25, 22)).years(items)
        XCTAssertEqual(morning.map(\.tag), ["2022", "2021", "2020"])
        XCTAssertEqual(morning.map(\.items.count), [2, 2, 2])
        XCTAssertEqual(morning, evening)
        XCTAssertNotEqual(makeRules(day(2026, 12, 25)).seed, makeRules(day(2026, 12, 26)).seed)
    }

    func testMonthsAreUsedWhenNothingMatchesTheDay() {
        let items = [day(2026, 12, 20), day(2026, 12, 1), day(2026, 11, 3), day(2025, 11, 9)].enumerated().map {
            WidgetRules.Item(id: "\($0.offset)", date: $0.element)
        }
        let groups = makeRules(day(2026, 12, 25)).months(items)
        XCTAssertEqual(groups.map(\.tag), ["Dec", "Nov", "Nov 2025"])
        XCTAssertEqual(groups[0].items.map(\.id), ["0", "1"])
        XCTAssertTrue(makeRules(day(2026, 12, 25)).months([]).isEmpty)
    }
}

final class WidgetLinkTests: XCTestCase {
    func testLinksKeepTheDayAndThePhoto() throws {
        // Apple's ids contain slashes.
        let start = Calendar(identifier: .gregorian).startOfDay(for: Date())
        let link = WidgetLink(kind: .onThisDay, day: start, photoID: "9F3-A/L0/001")
        XCTAssertEqual(WidgetLink(link.url), link)
        XCTAssertNil(try XCTUnwrap(WidgetLink(WidgetLink(kind: .today, day: start).url)).photoID)
    }

    func testOtherLinksAreIgnored() throws {
        for text in ["https://myroll.in/?day=2026-1-1", "myroll-widget://memory", "myroll-widget://other?day=2026-1-1", "myroll-widget://today?day=soon"] {
            XCTAssertNil(WidgetLink(try XCTUnwrap(URL(string: text))), text)
        }
    }
}

// MARK: - Notifications

final class NotificationPlanTests: XCTestCase {
    /// 1 January, so the day of the year is easy to follow.
    private let now = day(2027, 1, 1, 9)

    private func photos(_ count: Int, _ year: Int, _ month: Int, _ date: Int) -> [HomeEntry] {
        (0..<count).map { HomeEntry(id: "\(year)-\(month)-\(date)-\($0)", date: day(year, month, date)) }
    }

    private func screenshots(_ count: Int, _ date: Date = day(2026, 6, 1)) -> [HomeEntry] {
        (0..<count).map { HomeEntry(id: "s\($0)", date: date, isScreenshot: true) }
    }

    private func plan(_ entries: [HomeEntry], _ mode: NotificationMode = .daily, isPro: Bool = true) -> NotificationPlan {
        NotificationPlan(entries, mode: mode, isPro: isPro, calendar: utc)
    }

    func testAMemoryNeedsThreePhotosAndUsesTheFullestYear() throws {
        XCTAssertTrue(plan(photos(2, 2025, 1, 2)).upcoming(from: now).isEmpty)
        let found = plan(photos(3, 2026, 1, 2) + photos(5, 2024, 1, 2)).upcoming(from: now)
        XCTAssertEqual(found.count, 1)
        let memory = try XCTUnwrap(found.first)
        XCTAssertEqual(memory.id, "daily-2027-1-2")
        XCTAssertEqual(memory.title, "3 years ago today")
        XCTAssertEqual(memory.photoID, "2024-1-2-2")
        XCTAssertEqual(memory.hiddenText, "A memory from 3 years ago. Unlock to see it.")
    }

    func testVideosAndScreenshotsAreNotMemories() {
        let entries = (0..<3).map { HomeEntry(id: "\($0)", date: day(2025, 1, 2), isVideo: true) } + screenshots(3, day(2025, 1, 2))
        XCTAssertTrue(plan(entries).upcoming(from: now).isEmpty)
    }

    func testAtMostOneADayAndNoneAfterTodaysTime() {
        let entries = photos(3, 2025, 1, 1) + photos(3, 2024, 1, 1) + screenshots(20)
        let morning = plan(entries).upcoming(from: now)
        XCTAssertEqual(morning.count, 15)
        XCTAssertEqual(Set(morning.map(\.id)).count, morning.count)
        XCTAssertEqual(morning.first?.id, "daily-2027-1-1")
        XCTAssertEqual(plan(entries).upcoming(from: day(2027, 1, 1, 20)).first?.id, "daily-2027-1-2")
    }

    func testCleanupNeedsTwentyOldScreenshotsAndGoesFirstEveryThirdDay() {
        XCTAssertNil(plan(screenshots(19)).message(on: now))
        XCTAssertNil(plan(screenshots(20, day(2026, 12, 20))).message(on: now), "These aren't 30 days old yet")
        let entries = photos(3, 2025, 1, 2) + photos(3, 2025, 1, 3) + screenshots(20)
        XCTAssertEqual(plan(entries).message(on: day(2027, 1, 2, 20))?.category, "memory-2")
        XCTAssertEqual(plan(entries).message(on: day(2027, 1, 3, 20))?.category, "cleanup")
        XCTAssertEqual(plan(entries, .memoriesOnly).message(on: day(2027, 1, 3, 20))?.category, "memory-2")
    }

    func testEveryFewDaysIsEveryThirdDayWithDifferentWords() {
        let found = plan(screenshots(20), .fewDays).upcoming(from: now)
        XCTAssertEqual(found.map(\.day), [3, 6, 9, 12, 15])
        for index in 1..<found.count { XCTAssertNotEqual(found[index].title, found[index - 1].title) }
        // Android repeats one line in this mode.
        XCTAssertEqual(Set(found.map(\.title)).count, 3)
    }

    func testWithoutProOnlyCleanupIsSent() {
        let entries = photos(3, 2025, 1, 2) + screenshots(20)
        XCTAssertEqual(Set(plan(entries, isPro: false).upcoming(from: now).map(\.category)), ["cleanup"])
        XCTAssertTrue(plan(entries, .memoriesOnly, isPro: false).upcoming(from: now).isEmpty)
        XCTAssertTrue(plan(entries, .off).upcoming(from: now).isEmpty)
    }

    @MainActor
    func testTheChoiceIsRemembered() {
        let defaults = emptyDefaults("NotificationPlanTests")
        XCTAssertEqual(DailyNotifications(defaults: defaults).mode, .daily)
        XCTAssertFalse(DailyNotifications(defaults: defaults).isOn, "Nothing is on until iOS has allowed it")
        DailyNotifications(defaults: defaults).choose(.fewDays)
        XCTAssertEqual(DailyNotifications(defaults: defaults).mode, .fewDays)
        defaults.removePersistentDomain(forName: "NotificationPlanTests")
    }
}

// MARK: - Items shared from other apps

final class SharedMediaTests: XCTestCase {
    func testTakesTheFirstPhotoOrVideoType() {
        XCTAssertEqual(SharedMedia.kind(of: ["public.heic", "public.jpeg"]), SharedMedia.Kind(type: "public.heic", isVideo: false))
        XCTAssertEqual(SharedMedia.kind(of: ["public.url", "com.apple.quicktime-movie"]), SharedMedia.Kind(type: "com.apple.quicktime-movie", isVideo: true))
        XCTAssertNil(SharedMedia.kind(of: ["public.plain-text", "com.adobe.pdf"]))
        XCTAssertNil(SharedMedia.kind(of: []))
    }

    func testSaysWhatHappened() {
        XCTAssertEqual(SharedMedia.intro(count: 1, toAlbum: true), "The shared item will be added as a copy.")
        XCTAssertEqual(SharedMedia.intro(count: 3, toAlbum: false), "3 shared items will be saved as copies.")
        XCTAssertEqual(SharedMedia.result(saved: 2, failed: 0, album: "Trips"), "Added 2 items to Trips.")
        XCTAssertEqual(SharedMedia.result(saved: 1, failed: 0, album: nil), "Saved 1 item to Photos.")
        XCTAssertEqual(SharedMedia.result(saved: 2, failed: 1, album: "Trips"), "Added 2 items to Trips. 1 item couldn’t be added.")
        XCTAssertTrue(SharedMedia.result(saved: 0, failed: 2, album: nil).hasPrefix("2 items couldn’t be saved."))
    }

    func testAlbumNamesAreCleanedAndChecked() {
        func name(_ text: String) -> String? { try? AlbumName.check(text, existing: ["Trips"]).get() }
        XCTAssertEqual(name("  Goa / 2026 "), "Goa 2026")
        XCTAssertEqual(name(String(repeating: "a", count: 60))?.count, 48)
        XCTAssertNil(name(" / "))
        XCTAssertNil(name("trips"))
    }

    func testItemsSharedWithoutProWaitForMyRoll() {
        let defaults = emptyDefaults("SharedMediaTests")
        let inbox = SharedInbox(defaults: defaults)
        inbox.add(["a"])
        inbox.add([])
        inbox.add(["b"])
        XCTAssertEqual(inbox.ids, ["a", "b"])
        inbox.remove(["a"])
        XCTAssertEqual(inbox.ids, ["b"], "Items shared in the meantime must stay")
        XCTAssertEqual(SharedInbox(defaults: nil).ids, [])
    }
}
