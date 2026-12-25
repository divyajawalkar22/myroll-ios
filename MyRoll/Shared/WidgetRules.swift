import Foundation

/// What the widgets pick and say. Same rules as Android `WidgetMediaReader`, free of PhotoKit so they can be tested.
struct WidgetRules {
    struct Item: Equatable, Sendable {
        let id: String
        let date: Date
    }

    /// Items of one past year, or of one month, with the short label shown on their tile.
    struct Group: Equatable {
        let tag: String
        let items: [Item]
    }

    static let yearsBack = 25

    let today: Date
    var calendar = Calendar.current
    var locale = Locale.current

    /// The same all day, so a widget doesn't change its photo each time it is drawn.
    var seed: Int {
        let c = calendar.dateComponents([.year, .month, .day], from: today)
        return ((c.year ?? 0) * 12 + (c.month ?? 0)) * 31 + (c.day ?? 0)
    }

    var dayRange: DateInterval { Self.range(of: today, calendar) }

    /// Today's date in each past year. On 29 February, other years use the 28th.
    var pastRanges: [DateInterval] {
        (1...Self.yearsBack).compactMap { calendar.date(byAdding: .year, value: -$0, to: today) }.map { Self.range(of: $0, calendar) }
    }

    private static func range(of day: Date, _ calendar: Calendar) -> DateInterval {
        let start = calendar.startOfDay(for: day)
        return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start) ?? start)
    }

    private func year(_ date: Date) -> Int { calendar.component(.year, from: date) }

    func shuffled(_ items: [Item]) -> [Item] { Shuffle.apply(items, seed: seed) { $0.id } }

    // MARK: Memory

    /// "A YEAR AGO TODAY"
    func anniversaryLabel(_ date: Date) -> String {
        let years = year(today) - year(date)
        return years == 1 ? "A YEAR AGO TODAY" : "\(years) YEARS AGO TODAY"
    }

    /// "FROM MARCH 2024", when nothing was taken on this day.
    func monthLabel(_ date: Date) -> String { "FROM \(text(date, "LLLL").uppercased(with: locale)) \(year(date))" }

    /// "Trips, 2024": the album the photo is in and its year. Nothing is guessed.
    func title(album: String, _ date: Date) -> String {
        let name = album.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? String(year(date)) : "\(name), \(year(date))"
    }

    // MARK: On this day

    /// One group for each past year, newest first.
    func years(_ sameDay: [Item]) -> [Group] {
        Dictionary(grouping: sameDay) { year($0.date) }
            .sorted { $0.key > $1.key }
            .map { Group(tag: String($0.key), items: shuffled($0.value)) }
    }

    /// One group for each month, newest first. `recent` must be newest first too.
    func months(_ recent: [Item]) -> [Group] {
        var groups: [Group] = []
        var month: [Item] = []
        func close() {
            guard let date = month.first?.date else { return }
            groups.append(Group(tag: text(date, year(date) == year(today) ? "LLL" : "LLL yyyy"), items: month))
            month = []
        }
        for item in recent {
            if let last = month.last, !calendar.isDate(last.date, equalTo: item.date, toGranularity: .month) { close() }
            month.append(item)
        }
        close()
        return groups
    }

    private func text(_ date: Date, _ format: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}
