import Foundation

/// Photos and videos by year, month and day, for the timeline, the calendar and Albums › Photos.
/// `items` must be newest first, and stay in that order. Items without a date are skipped.
struct MediaCalendar<Item> {
    struct Month: Identifiable {
        let year: Int
        let month: Int
        var items: [Item]
        /// Orders months, and stays the same when the library changes.
        var id: Int { MediaCalendar.monthKey(year, month) }
    }

    struct Year: Identifiable {
        let year: Int
        let months: [Month]
        var id: Int { year }
        var count: Int { months.reduce(0) { $0 + $1.items.count } }
    }

    /// Newest first.
    private(set) var years: [Year] = []
    private(set) var days: [Int: [Item]] = [:]

    static func monthKey(_ year: Int, _ month: Int) -> Int { year * 12 + month - 1 }
    static func dayKey(_ year: Int, _ month: Int, _ day: Int) -> Int { year * 10_000 + month * 100 + day }

    init() {}

    init(_ items: [Item], calendar: Calendar = .current, date: (Item) -> Date?) {
        var months: [Int: Month] = [:]
        for item in items {
            guard let date = date(item) else { continue }
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            guard let year = c.year, let month = c.month, let day = c.day else { continue }
            months[Self.monthKey(year, month), default: Month(year: year, month: month, items: [])].items.append(item)
            days[Self.dayKey(year, month, day), default: []].append(item)
        }
        years = Dictionary(grouping: months.values, by: \.year)
            .map { year, months in Year(year: year, months: months.sorted { $0.month > $1.month }) }
            .sorted { $0.year > $1.year }
    }

    var months: [Month] { years.flatMap(\.months) }
    func month(_ key: Int) -> Month? { years.first { $0.year == key / 12 }?.months.first { $0.id == key } }
}

extension MediaCalendar where Item == MediaItem {
    /// Sorts a large library without holding up the screen.
    static func make(_ items: [MediaItem]) async -> MediaCalendar {
        await Task.detached(priority: .userInitiated) { MediaCalendar(items) { $0.date } }.value
    }
}
