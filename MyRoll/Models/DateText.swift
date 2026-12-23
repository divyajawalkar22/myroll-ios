import Foundation

/// Names of days and months from plain numbers.
enum DateText {
    static func date(_ year: Int, _ month: Int, _ day: Int = 1) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }

    /// "March 2026"
    static func month(_ year: Int, _ month: Int) -> String { date(year, month).formatted(.dateTime.month(.wide).year()) }
    /// "Mar"
    static func shortMonth(_ month: Int) -> String { date(2000, month).formatted(.dateTime.month(.abbreviated)) }
    /// "3 Mar 2026"
    static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated).year()) }
}
