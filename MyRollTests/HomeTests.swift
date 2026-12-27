import XCTest
@testable import MyRoll

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private let english = Locale(identifier: "en_GB")

private func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

final class HomeMemoryTests: XCTestCase {
    private func build(_ entries: [HomeEntry], seed: Int = 0, now: Date = day(2026, 1, 15)) -> [HomeMemory] {
        HomeMemory.build(from: entries, seed: seed, now: now, calendar: utc, locale: english)
    }

    func testOnThisDayComesFirstNewestYearFirst() {
        let memories = build([
            HomeEntry(id: "a", date: day(2025, 1, 15)), HomeEntry(id: "b", date: day(2023, 1, 15), isVideo: true),
            HomeEntry(id: "today", date: day(2026, 1, 15)),
        ])
        XCTAssertEqual(memories.map(\.title), ["1 year ago", "3 years ago"])
        XCTAssertEqual(memories[1].meta, "15 Jan 2023 · 1 video")
        XCTAssertEqual(memories[0].target, .day(utc.startOfDay(for: day(2025, 1, 15))))
    }

    func testLastMonthInJanuaryIsDecemberAndNeedsThreeItems() {
        let two = (1...2).map { HomeEntry(id: "\($0)", date: day(2025, 12, $0)) }
        XCTAssertFalse(build(two).contains { $0.id == "last-month" })
        let memory = build(two + [HomeEntry(id: "3", date: day(2025, 12, 3), isFavorite: true)]).first
        XCTAssertEqual(memory?.kicker, "LAST MONTH")
        XCTAssertEqual(memory?.target, .month(title: "December", year: 2025, month: 12))
        XCTAssertEqual(memory?.coverID, "3", "A favorite makes the best cover")
    }

    func testThereIsAlwaysAMemoryForAnyPhoto() {
        XCTAssertTrue(build([]).isEmpty)
        XCTAssertEqual(build([HomeEntry(id: "a", date: nil)]).first?.target, .single("a"))
        let sameDay = [HomeEntry(id: "a", date: day(2020, 6, 1, 9)), HomeEntry(id: "b", date: day(2020, 6, 1, 8))]
        XCTAssertEqual(build(sameDay).first?.title, "1 June")
    }

    func testShuffleTurnsTheRow() {
        let entries = [HomeEntry(id: "a", date: day(2025, 1, 15)), HomeEntry(id: "b", date: day(2024, 1, 15))]
        XCTAssertEqual(build(entries, seed: 1).map(\.title), ["2 years ago", "1 year ago"])
    }
}

final class RollStatsTests: XCTestCase {
    /// 23 December 2026 is a Wednesday.
    private let now = day(2026, 12, 23)

    func testWeeksStartOnMondayAndSplitByKind() {
        let counts = RollCount.perDay([
            HomeEntry(id: "1", date: day(2026, 12, 21, 1)), HomeEntry(id: "2", date: day(2026, 12, 21, 23), isVideo: true),
            HomeEntry(id: "3", date: now, isScreenshot: true), HomeEntry(id: "4", date: day(2026, 12, 20)), HomeEntry(id: "5", date: nil),
        ], calendar: utc)
        let week = RollWeek(weeksAgo: 0, perDay: counts, now: now, calendar: utc, locale: english)
        XCTAssertEqual(week.label, "THIS WEEK")
        XCTAssertEqual(week.days.first, utc.startOfDay(for: day(2026, 12, 21)))
        XCTAssertEqual(week.counts.map(\.total), [2, 0, 1, 0, 0, 0, 0])
        XCTAssertEqual(week.total, RollCount(photos: 1, videos: 1, screenshots: 1))
        XCTAssertEqual(week.change, "↑ 200%")
    }

    func testOlderWeeksShowTheirDates() {
        func label(_ ago: Int) -> String { RollWeek(weeksAgo: ago, perDay: [:], now: now, calendar: utc, locale: english).label }
        XCTAssertEqual(label(1), "LAST WEEK")
        XCTAssertEqual(label(2), "DEC 7 – 13")
        XCTAssertEqual(label(3), "NOV 30 – DEC 6")
    }

    func testChangeNeedsSomethingToCompareWith() {
        XCTAssertNil(RollWeek.changeText(now: 5, before: 0))
        XCTAssertNil(RollWeek.changeText(now: 5, before: 5))
        XCTAssertEqual(RollWeek.changeText(now: 1, before: 4), "↓ 75%")
    }
}

final class MediaCalendarTests: XCTestCase {
    func testGroupsByYearMonthAndDayNewestFirst() {
        let dates: [Date?] = [day(2025, 1, 5), nil, day(2024, 3, 20), day(2024, 3, 1), day(2023, 12, 31)]
        let calendar = MediaCalendar(dates, calendar: utc) { $0 }
        XCTAssertEqual(calendar.years.map(\.year), [2025, 2024, 2023])
        XCTAssertEqual(calendar.years.map(\.count), [1, 2, 1])
        XCTAssertEqual(calendar.months.map(\.month), [1, 3, 12])
        XCTAssertEqual(calendar.days[MediaCalendar<Date?>.dayKey(2024, 3, 20)]?.count, 1)
        let december = MediaCalendar<Date?>.monthKey(2023, 12)
        XCTAssertEqual(december + 1, MediaCalendar<Date?>.monthKey(2024, 1), "The next month is always one more")
        XCTAssertEqual(calendar.month(december)?.items.count, 1)
    }
}

final class PhotoCheckTests: XCTestCase {
    private func image(_ value: (Int, Int) -> Int) -> PhotoCheck.Gray {
        PhotoCheck.Gray(pixels: (0..<72 * 72).map { value($0 % 72, $0 / 72) }, width: 72, height: 72)
    }

    func testFlatPicturesCountAsBlurryAndSharpEdgesDoNot() {
        XCTAssertLessThan(PhotoCheck.sharpness(image { x, _ in x }), PhotoCheck.blurLimit)
        XCTAssertGreaterThan(PhotoCheck.sharpness(image { x, y in (x + y) % 2 * 255 }), PhotoCheck.blurLimit)
    }

    func testAFingerprintIgnoresBrightnessButNotTheSubject() throws {
        let dark = try XCTUnwrap(PhotoCheck.fingerprint(image { x, _ in 80 - x }))
        XCTAssertEqual(dark, PhotoCheck.fingerprint(image { x, _ in 180 - x }))
        XCTAssertEqual(PhotoCheck.fingerprint(image { x, _ in x }), 0)
        XCTAssertEqual(dark, .max)
    }

    func testOnlyLookAlikesTakenCloseTogetherAreGrouped() {
        func shot(_ id: String, _ hour: Int, _ hash: UInt64) -> PhotoCheck.Print { .init(id: id, date: day(2026, 5, 1, hour), hash: hash) }
        let groups = PhotoCheck.similarGroups([
            shot("a", 8, 0), shot("b", 9, 0b111), shot("different", 9, .max), shot("late", 20, 0),
        ])
        XCTAssertEqual(groups, [["b", "a"]])
    }
}

@MainActor
final class TagStoreTests: XCTestCase {
    private func makeStore() -> MetadataStore {
        MetadataStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json"))
    }

    func testRenamingToAnExistingTagJoinsThem() {
        let store = makeStore()
        store.setTags(["Trip", "Beach"], for: "1")
        store.setTags(["Travel"], for: "2")
        store.togglePin("Trip")
        store.renameTag("trip", to: "travel")
        XCTAssertEqual(store.tags(for: "1"), ["Travel", "Beach"])
        XCTAssertEqual(store.tagCounts["travel"], 2)
        XCTAssertNil(store.tagLibrary["trip"])
        XCTAssertEqual(store.tagLibrary["travel"]?.pinned, true)
    }

    func testATitleIsSavedFoundAndRemoved() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        // Saved by a version without titles: its tags must survive.
        try Data(#"{"tagsByItem":{"1":["Trip"]},"tagLibrary":{},"albumCovers":{},"albumOrder":[]}"#.utf8).write(to: file)
        let store = MetadataStore(fileURL: file)
        XCTAssertEqual(store.tags(for: "1"), ["Trip"])
        store.setTitle("  Goa sunset ", for: "1")
        let reopened = MetadataStore(fileURL: file)
        XCTAssertEqual(reopened.titles["1"], "Goa sunset")
        XCTAssertEqual(reopened.itemIDs(withTitleMatching: "SUNSET"), ["1"])
        reopened.setTitle(" ", for: "1")
        XCTAssertNil(reopened.titles["1"])
    }

    func testDeletingATagTakesItOffEveryItem() {
        let store = makeStore()
        store.setTags(["Trip", "Beach"], for: "1")
        store.setTags(["Trip"], for: "2")
        store.deleteTag("Trip")
        XCTAssertEqual(store.tags(for: "1"), ["Beach"])
        XCTAssertNil(store.tagsByItem["2"])
        XCTAssertFalse(store.tagSuggestions.contains { $0.name == "Trip" })
    }
}
