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

    func testTagNormalizationMatchesAndroid() {
        let long = String(repeating: "a", count: 40)
        XCTAssertEqual(
            MetadataStore.normalizeTags(["  Travel ", "travel", "", "Birthday", long]),
            ["Travel", "Birthday", String(repeating: "a", count: 32)]
        )
    }
}
