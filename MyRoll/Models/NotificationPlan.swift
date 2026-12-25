import Foundation

/// How often MyRoll may notify. Android equivalent: `NotificationMode`.
enum NotificationMode: String, CaseIterable, Sendable {
    case daily, fewDays, memoriesOnly, off
}

/// One notification, ready to schedule.
struct PlannedNotification: Equatable, Sendable {
    let year: Int
    let month: Int
    let day: Int
    let title: String
    let body: String
    /// What the lock screen shows instead while the iPhone hides previews.
    let hiddenText: String
    /// Notifications with the same hidden text share a category, because iOS keeps that text there.
    let category: String
    var photoID: String?

    static let idPrefix = "daily-"
    /// One per date, so there can never be two on the same day.
    var id: String { "\(Self.idPrefix)\(year)-\(month)-\(day)" }
}

/// Decides what to send on each coming day, from the user's own library. Same rules and words as Android `DailyNotifications`.
///
/// iOS doesn't promise to wake an app every day, so the coming days are prepared whenever MyRoll opens.
/// Short enough that a photo deleted in Apple Photos doesn't linger for long.
struct NotificationPlan {
    static let hour = 20
    static let daysAhead = 14
    private static let screenshotsNeeded = 20
    private static let photosNeeded = 3

    private let mode: NotificationMode
    private let isPro: Bool
    private let calendar: Calendar
    /// Photos by month and day, then by year. Newest first.
    private var photos: [Int: [Int: [String]]] = [:]
    private var screenshots: [Date] = []

    /// `entries` must be newest first and without trashed items.
    init(_ entries: [HomeEntry], mode: NotificationMode, isPro: Bool, calendar: Calendar = Calendar(identifier: .gregorian)) {
        self.mode = mode
        self.isPro = isPro
        self.calendar = calendar
        for entry in entries where !entry.isVideo {
            guard let date = entry.date else { continue }
            if entry.isScreenshot {
                screenshots.append(date)
            } else {
                let c = calendar.dateComponents([.year, .month, .day], from: date)
                photos[Self.key(c), default: [:]][c.year ?? 0, default: []].append(entry.id)
            }
        }
    }

    private static func key(_ c: DateComponents) -> Int { (c.month ?? 0) * 100 + (c.day ?? 0) }

    /// The coming days, starting with today if its time hasn't passed.
    func upcoming(from now: Date) -> [PlannedNotification] {
        (0...Self.daysAhead).compactMap { offset -> PlannedNotification? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                  let time = calendar.date(bySettingHour: Self.hour, minute: 0, second: 0, of: day), time > now else { return nil }
            return message(on: time)
        }
    }

    /// Nil when there is nothing worth saying that day.
    func message(on date: Date) -> PlannedNotification? {
        guard mode != .off else { return nil }
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        if mode == .fewDays && dayOfYear % 3 != 0 { return nil }
        // Counts the days that can have a notification, so "every few days" gets different words too.
        let turn = mode == .fewDays ? dayOfYear / 3 : dayOfYear
        let line = (turn + turn / 3) % 3

        let memory = self.memory(on: date)
        let hasCleanup = mode != .memoriesOnly && hasOldScreenshots(on: date)
        // Mostly memories. Every third time cleanup goes first when there is enough to clear.
        if hasCleanup, memory == nil || turn % 3 == 0 { return cleanup(on: date, line: line) }
        return memory.map { self.notification(for: $0, on: date, line: line) }
    }

    // MARK: Memories

    private struct Memory {
        let years: Int
        let photoID: String
    }

    /// The past year with the most photos on this date, if it has at least three.
    /// Free users can't open Memories, so they don't get these.
    private func memory(on date: Date) -> Memory? {
        guard isPro else { return nil }
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let thisYear = c.year ?? 0
        let past = (photos[Self.key(c)] ?? [:]).filter { $0.key < thisYear && $0.value.count >= Self.photosNeeded }
        // With equal counts the newest year wins.
        guard let best = past.max(by: { a, b in a.value.count == b.value.count ? a.key < b.key : a.value.count < b.value.count }) else { return nil }
        return Memory(years: thisYear - best.key, photoID: best.value[best.value.count / 2])
    }

    private func notification(for memory: Memory, on date: Date, line: Int) -> PlannedNotification {
        let years = memory.years == 1 ? "1 year ago" : "\(memory.years) years ago"
        let lines = ["Remember this?", "Take a quick look back.", "One from the archive."]
        return make(on: date, title: "\(years) today", body: lines[line], hidden: "A memory from \(years). Unlock to see it.",
                    category: "memory-\(memory.years)", photoID: memory.photoID)
    }

    // MARK: Cleanup

    /// Screenshots that will be older than 30 days by then, the same idea as Home's "old screenshots".
    private func hasOldScreenshots(on date: Date) -> Bool {
        let limit = date.addingTimeInterval(-30 * 24 * 60 * 60)
        return screenshots.lazy.filter { $0 < limit }.prefix(Self.screenshotsNeeded).count == Self.screenshotsNeeded
    }

    private func cleanup(on date: Date, line: Int) -> PlannedNotification {
        let titles = ["Your screenshots are piling up", "Quick clean?", "Clear the clutter"]
        let bodies = ["Swipe a few away. Takes a minute.", "Old screenshots are taking up space.", "A minute of swiping, a lighter gallery."]
        return make(on: date, title: titles[line], body: bodies[line], hidden: "Time for a quick clean. Unlock to see it.",
                    category: "cleanup", photoID: nil)
    }

    private func make(on date: Date, title: String, body: String, hidden: String, category: String, photoID: String?) -> PlannedNotification {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return PlannedNotification(year: c.year ?? 0, month: c.month ?? 0, day: c.day ?? 0, title: title, body: body,
                                   hiddenText: hidden, category: category, photoID: photoID)
    }
}
