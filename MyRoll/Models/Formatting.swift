import Foundation

/// Pure helpers ported from the Android app. Kept free of PhotoKit so they can be unit tested.
enum Formatting {
    /// Same output as Android `formatStorageSize` (1024-based units, one decimal).
    static func storageSize(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 B" }
        let kb = Double(bytes) / 1024
        let mb = kb / 1024
        let gb = mb / 1024
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        if mb >= 1 { return String(format: "%.1f MB", mb) }
        if kb >= 1 { return String(format: "%.1f KB", kb) }
        return "\(bytes) B"
    }

    /// "m:ss", or "h:mm:ss" from an hour, like Android `formatPlaybackTime`.
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "Date unknown" }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// Android `homeGreeting`.
    static func greeting(hour: Int, name: String) -> String {
        let base: String
        switch hour {
        case 5...11: base = "Good morning"
        case 12...16: base = "Good afternoon"
        case 17...21: base = "Good evening"
        default: base = "Welcome back"
        }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty || clean.caseInsensitiveCompare("You") == .orderedSame { return base }
        return "\(base), \(clean)"
    }
}

/// One month of media, like Android `TimelineMonthGroup`.
struct MonthGroup<Item>: Identifiable {
    let year: Int
    let month: Int
    let label: String
    let items: [Item]
    var id: String { "\(year)-\(month)" }
}

struct DayCount: Identifiable, Equatable {
    let date: Date
    let count: Int
    var id: Date { date }
}

enum Timeline {
    /// Groups items by year and month, newest month first. Items without a date are skipped.
    static func monthGroups<Item>(
        _ items: [Item],
        calendar: Calendar = .current,
        date: (Item) -> Date?
    ) -> [MonthGroup<Item>] {
        var buckets: [DateComponents: [Item]] = [:]
        for item in items {
            guard let d = date(item) else { continue }
            let key = calendar.dateComponents([.year, .month], from: d)
            buckets[key, default: []].append(item)
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return buckets
            .compactMap { key, value -> MonthGroup<Item>? in
                guard let year = key.year, let month = key.month,
                      let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return nil }
                return MonthGroup(year: year, month: month, label: formatter.string(from: first), items: value)
            }
            .sorted { ($0.year, $0.month) > ($1.year, $1.month) }
    }

    /// Rolling 7-day window ending `endingDaysAgo` days before today (Android week navigation).
    static func week(endingDaysAgo: Int, now: Date = Date(), calendar: Calendar = .current) -> (start: Date, end: Date) {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: -endingDaysAgo, to: today) ?? today
        let start = calendar.date(byAdding: .day, value: -6, to: end) ?? end
        return (start, end)
    }

    /// "This week", "Last week", or "3 Mar – 9 Mar".
    static func weekTitle(weeksAgo: Int, start: Date, end: Date, calendar: Calendar = .current) -> String {
        switch weeksAgo {
        case 0: return "This week"
        case 1: return "Last week"
        default:
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "en_GB")
            formatter.dateFormat = "d MMM"
            return "\(formatter.string(from: start)) – \(formatter.string(from: end))"
        }
    }

    /// Counts per day for the 7 days starting at `weekStart` (Android `galleryActivityForWeek`).
    static func dailyCounts(dates: [Date], weekStart: Date, calendar: Calendar = .current) -> [DayCount] {
        let start = calendar.startOfDay(for: weekStart)
        var counts: [Date: Int] = [:]
        for d in dates { counts[calendar.startOfDay(for: d), default: 0] += 1 }
        return (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return DayCount(date: day, count: counts[day] ?? 0)
        }
    }
}
