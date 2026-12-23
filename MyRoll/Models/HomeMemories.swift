import Foundation

/// What Home needs to know about one photo or video. Free of PhotoKit, so the rules below can be tested.
struct HomeEntry: Sendable {
    let id: String
    let date: Date?
    var isVideo = false
    var isFavorite = false
    var isScreenshot = false
}

/// One card in the Memories row, built from the user's own library.
struct HomeMemory: Identifiable, Equatable, Sendable {
    enum Target: Hashable, Sendable {
        case day(Date)
        case month(title: String, year: Int, month: Int)
        case favorites
        case single(String)
    }

    let id: String
    let coverID: String
    let kicker: String
    let title: String
    let meta: String
    let target: Target

    /// "On this day" for every earlier year, last month, this month in earlier years, and favorites.
    /// `seed` (from Shuffle) rotates the order and the covers. Same rules as Android `buildHomeMemories`.
    static func build(
        from entries: [HomeEntry], seed: Int, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current
    ) -> [HomeMemory] {
        guard !entries.isEmpty else { return [] }

        func text(_ date: Date, _ format: String) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = locale
            formatter.dateFormat = format
            return formatter.string(from: date)
        }
        func cover(_ items: [HomeEntry]) -> String {
            let favorites = items.filter(\.isFavorite)
            let photos = items.filter { !$0.isVideo }
            let pool = favorites.isEmpty ? (photos.isEmpty ? items : photos) : favorites
            return pool[seed % pool.count].id
        }

        let today = calendar.dateComponents([.year, .month, .day], from: now)
        let thisYear = today.year ?? 0, thisMonth = today.month ?? 1
        var onThisDay: [Int: [HomeEntry]] = [:]
        var sameMonth: [Int: [HomeEntry]] = [:]
        var lastMonthItems: [HomeEntry] = []
        let lastMonth = (year: thisMonth == 1 ? thisYear - 1 : thisYear, month: thisMonth == 1 ? 12 : thisMonth - 1)
        for entry in entries {
            guard let date = entry.date else { continue }
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            guard let year = c.year, let month = c.month else { continue }
            if year == lastMonth.year, month == lastMonth.month { lastMonthItems.append(entry) }
            if month == thisMonth, year < thisYear {
                sameMonth[year, default: []].append(entry)
                if c.day == today.day { onThisDay[year, default: []].append(entry) }
            }
        }

        var result: [HomeMemory] = []
        for (year, items) in onThisDay.sorted(by: { $0.key > $1.key }) {
            guard let date = items.first?.date else { continue }
            let years = thisYear - year
            result.append(HomeMemory(
                id: "day-\(year)", coverID: cover(items), kicker: "ON THIS DAY",
                title: years == 1 ? "1 year ago" : "\(years) years ago",
                meta: "\(text(date, "d MMM yyyy")) · \(countLabel(items))",
                target: .day(calendar.startOfDay(for: date))
            ))
        }
        if lastMonthItems.count >= 3, let date = lastMonthItems.first?.date {
            let name = text(date, "LLLL")
            result.append(HomeMemory(
                id: "last-month", coverID: cover(lastMonthItems), kicker: "LAST MONTH", title: name,
                meta: countLabel(lastMonthItems), target: .month(title: name, year: lastMonth.year, month: lastMonth.month)
            ))
        }
        for (year, items) in sameMonth.sorted(by: { $0.key > $1.key }) where items.count >= 3 {
            guard let date = items.first?.date else { continue }
            let years = thisYear - year
            let title = "\(text(date, "LLLL")) \(year)"
            result.append(HomeMemory(
                id: "month-\(year)", coverID: cover(items), kicker: years == 1 ? "A YEAR AGO" : "\(years) YEARS AGO",
                title: title, meta: countLabel(items), target: .month(title: title, year: year, month: thisMonth)
            ))
        }
        let favorites = entries.filter(\.isFavorite)
        if !favorites.isEmpty {
            result.append(HomeMemory(
                id: "favorites", coverID: favorites[seed % favorites.count].id, kicker: "FAVORITES",
                title: "Your favorites", meta: countLabel(favorites), target: .favorites
            ))
        }

        // Nothing matched: the newest few days that have several shots, or any moment at all.
        if result.isEmpty {
            var days: [Date: [HomeEntry]] = [:]
            for entry in entries { if let date = entry.date { days[calendar.startOfDay(for: date), default: []].append(entry) } }
            for (day, items) in days.filter({ $0.value.count >= 2 }).sorted(by: { $0.key > $1.key }).prefix(3) {
                result.append(HomeMemory(
                    id: "recent-\(day.timeIntervalSinceReferenceDate)", coverID: cover(items), kicker: "FROM YOUR ROLL",
                    title: text(day, "d MMMM"), meta: countLabel(items), target: .day(day)
                ))
            }
        }
        if result.isEmpty {
            let id = cover(entries)
            result.append(HomeMemory(id: "roll", coverID: id, kicker: "FROM YOUR ROLL", title: "A moment", meta: "", target: .single(id)))
        }
        let shift = seed % result.count
        return Array(result[shift...] + result[..<shift])
    }

    /// "12 photos · 1 video"
    static func countLabel(_ items: [HomeEntry]) -> String {
        let videos = items.filter(\.isVideo).count
        return countLabel(photos: items.count - videos, videos: videos)
    }

    static func countLabel(photos: Int, videos: Int) -> String {
        [photos > 0 ? (photos == 1 ? "1 photo" : "\(photos.formatted()) photos") : nil,
         videos > 0 ? (videos == 1 ? "1 video" : "\(videos.formatted()) videos") : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// Photos, videos and screenshots taken on one day.
struct RollCount: Equatable, Sendable {
    var photos = 0
    var videos = 0
    var screenshots = 0
    var total: Int { photos + videos + screenshots }

    static func + (a: RollCount, b: RollCount) -> RollCount {
        RollCount(photos: a.photos + b.photos, videos: a.videos + b.videos, screenshots: a.screenshots + b.screenshots)
    }

    /// Counts per day, by the start of that day.
    static func perDay(_ entries: [HomeEntry], calendar: Calendar = .current) -> [Date: RollCount] {
        var days: [Date: RollCount] = [:]
        for entry in entries {
            guard let date = entry.date else { continue }
            let day = calendar.startOfDay(for: date)
            if entry.isVideo { days[day, default: RollCount()].videos += 1 }
            else if entry.isScreenshot { days[day, default: RollCount()].screenshots += 1 }
            else { days[day, default: RollCount()].photos += 1 }
        }
        return days
    }
}

/// One page of the stats card: Monday to Sunday.
struct RollWeek {
    let label: String
    let days: [Date]
    let counts: [RollCount]
    let total: RollCount
    /// "↑ 24%" against the week before. Nil when there is nothing to compare.
    let change: String?

    init(weeksAgo: Int, perDay: [Date: RollCount], now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) {
        let today = calendar.startOfDay(for: now)
        // Weekday 2 is Monday in every calendar setting.
        let sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset - sinceMonday - weeksAgo * 7, to: today) ?? today }
        let days = (0..<7).map(day)
        self.days = days
        counts = days.map { perDay[$0] ?? RollCount() }
        total = counts.reduce(RollCount(), +)
        change = Self.changeText(now: total.total, before: (-7..<0).reduce(0) { $0 + (perDay[day($1)]?.total ?? 0) })
        switch weeksAgo {
        case 0: label = "THIS WEEK"
        case 1: label = "LAST WEEK"
        default:
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = locale
            formatter.dateFormat = "MMM d"
            let sameMonth = calendar.component(.month, from: days[0]) == calendar.component(.month, from: days[6])
            let end = sameMonth ? String(calendar.component(.day, from: days[6])) : formatter.string(from: days[6])
            label = "\(formatter.string(from: days[0])) – \(end)".uppercased()
        }
    }

    static func changeText(now: Int, before: Int) -> String? {
        guard before > 0 else { return nil }
        let percent = Int((Double(now - before) * 100 / Double(before)).rounded())
        return percent > 0 ? "↑ \(percent)%" : percent < 0 ? "↓ \(-percent)%" : nil
    }
}
