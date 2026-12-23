import Foundation

/// When a photo was taken, in the words the sorter uses. Android equivalent: `takenAt`.
struct TakenDate: Equatable {
    /// "Today", "Yesterday" or "Tuesday, 3 Mar 2026".
    let day: String
    /// "2 years ago". Nil for the last two months, when the date says enough.
    let ago: String?
    let time: String
    /// Everything on one line, for the details.
    let full: String

    init?(_ date: Date?, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) {
        guard let date else { return nil }
        func text(_ template: String) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = locale
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }
        let start = calendar.startOfDay(for: date), today = calendar.startOfDay(for: now)
        switch calendar.dateComponents([.day], from: start, to: today).day {
        case 0: day = "Today"
        case 1: day = "Yesterday"
        default: day = text("EEEEdMMMyyyy")
        }
        let past = calendar.dateComponents([.year, .month], from: start, to: today)
        switch (past.year ?? 0, past.month ?? 0) {
        case (2..., _): ago = "\(past.year ?? 0) years ago"
        case (1, _): ago = "A year ago"
        case (0, 2...): ago = "\(past.month ?? 0) months ago"
        default: ago = nil
        }
        time = text("jmm")
        full = text("EEEdMMMyyyyjmm")
    }
}
