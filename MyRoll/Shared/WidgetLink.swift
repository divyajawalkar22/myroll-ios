import Foundation

/// What a widget tap asks MyRoll to open. Android equivalent: `WidgetLaunch`.
struct WidgetLink: Equatable {
    enum Kind: String {
        case memory, today, onThisDay = "onthisday"
    }

    let kind: Kind
    /// The day the photo was taken, or today for the Today widget.
    let day: Date
    var photoID: String?

    /// Days are written the same way whatever calendar the user has chosen in Settings.
    private static var calendar: Calendar { Calendar(identifier: .gregorian) }

    var url: URL {
        let parts = Self.calendar.dateComponents([.year, .month, .day], from: day)
        var link = URLComponents()
        link.scheme = "myroll-widget"
        link.host = kind.rawValue
        link.queryItems = [URLQueryItem(name: "day", value: "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)")]
        if let photoID { link.queryItems?.append(URLQueryItem(name: "photo", value: photoID)) }
        return link.url ?? URL(fileURLWithPath: "/")
    }

    init(kind: Kind, day: Date, photoID: String? = nil) {
        self.kind = kind
        self.day = day
        self.photoID = photoID
    }

    /// Nil for anything that isn't a complete widget link.
    init?(_ url: URL) {
        guard let link = URLComponents(url: url, resolvingAgainstBaseURL: false), link.scheme == "myroll-widget",
              let kind = link.host.flatMap(Kind.init(rawValue:)) else { return nil }
        func value(_ name: String) -> String? { link.queryItems?.first { $0.name == name }?.value }
        let numbers = (value("day") ?? "").split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3,
              let day = Self.calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2]))
        else { return nil }
        self.init(kind: kind, day: day, photoID: value("photo"))
    }
}
