import XCTest
@testable import MyRoll

final class FormattingTests: XCTestCase {
    func testStorageSizeMatchesAndroid() {
        XCTAssertEqual(Formatting.storageSize(0), "0 B")
        XCTAssertEqual(Formatting.storageSize(512), "512 B")
        XCTAssertEqual(Formatting.storageSize(1536), "1.5 KB")
        XCTAssertEqual(Formatting.storageSize(5 * 1024 * 1024), "5.0 MB")
        XCTAssertEqual(Formatting.storageSize(3 * 1024 * 1024 * 1024), "3.0 GB")
    }

    func testDuration() {
        XCTAssertEqual(Formatting.duration(0), "0:00")
        XCTAssertEqual(Formatting.duration(9.7), "0:09")
        XCTAssertEqual(Formatting.duration(125), "2:05")
        XCTAssertEqual(Formatting.duration(3725), "1:02:05")
    }

    func testGreeting() {
        XCTAssertEqual(Formatting.greeting(hour: 8, name: ""), "Good morning")
        XCTAssertEqual(Formatting.greeting(hour: 13, name: " Divya "), "Good afternoon, Divya")
        XCTAssertEqual(Formatting.greeting(hour: 19, name: "you"), "Good evening")
        XCTAssertEqual(Formatting.greeting(hour: 2, name: "Sam"), "Welcome back, Sam")
    }

    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func testMonthGroupsNewestFirstAndSkipsMissingDates() {
        let dates: [Date?] = [date(2024, 3, 1), nil, date(2025, 1, 5), date(2024, 3, 20), date(2023, 12, 31)]
        let groups = Timeline.monthGroups(dates, calendar: utcCalendar) { $0 }
        XCTAssertEqual(groups.map(\.id), ["2025-1", "2024-3", "2023-12"])
        XCTAssertEqual(groups.map { $0.items.count }, [1, 2, 1])
    }

    func testDailyCounts() {
        let weekStart = date(2026, 11, 30)
        let dates = [date(2026, 11, 30), date(2026, 11, 30), date(2026, 12, 2), date(2026, 12, 20)]
        let days = Timeline.dailyCounts(dates: dates, weekStart: weekStart, calendar: utcCalendar)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.map(\.count), [2, 0, 1, 0, 0, 0, 0])
    }
}

final class PortedLogicTests: XCTestCase {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        utc.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    func testDayGroupLabels() {
        let now = day(2026, 12, 2)
        XCTAssertEqual(DayGroup.label(for: day(2026, 12, 2), now: now, calendar: utc), "Today")
        XCTAssertEqual(DayGroup.label(for: day(2026, 12, 1), now: now, calendar: utc), "Yesterday")
        XCTAssertEqual(DayGroup.label(for: day(2026, 3, 3), now: now, calendar: utc), "Tue, 3 March")
        XCTAssertEqual(DayGroup.label(for: day(2024, 3, 3), now: now, calendar: utc), "Sun, 3 March 2024")
        XCTAssertEqual(DayGroup.label(for: nil, now: now, calendar: utc), "Earlier")
    }

    func testWeekWindowAndTitles() {
        let now = day(2026, 12, 2)
        let window = Timeline.week(endingDaysAgo: 14, now: now, calendar: utc)
        XCTAssertEqual(utc.dateComponents([.month, .day], from: window.end), DateComponents(month: 11, day: 18))
        XCTAssertEqual(utc.dateComponents([.month, .day], from: window.start), DateComponents(month: 11, day: 12))
        XCTAssertEqual(Timeline.weekTitle(weeksAgo: 0, start: window.start, end: window.end, calendar: utc), "This week")
        XCTAssertEqual(Timeline.weekTitle(weeksAgo: 1, start: window.start, end: window.end, calendar: utc), "Last week")
        XCTAssertEqual(Timeline.weekTitle(weeksAgo: 2, start: window.start, end: window.end, calendar: utc), "12 Nov – 18 Nov")
    }

    func testTagNormalizationMatchesAndroid() {
        let long = String(repeating: "a", count: 40)
        XCTAssertEqual(
            MetadataStore.normalizeTags(["  Travel ", "travel", "", "Birthday", long]),
            ["Travel", "Birthday", String(repeating: "a", count: 32)]
        )
    }
}
