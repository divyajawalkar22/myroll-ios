import CoreGraphics
import Foundation

/// Which part of the library the Sort tab shows.
enum SortScope: Hashable {
    case all
    case album(String)
    case favorites
    /// Screenshots older than 30 days.
    case oldScreenshots
    /// Everything taken on one day, from the Today widget.
    case day(Date)
}

/// Something another screen asks the Sort tab to do.
enum SortRequest: Equatable {
    /// Continue where the user left off, in the current scope.
    case resume
    /// A new shuffle of what is showing, from the top (tapping Sort again).
    case shuffle
    case shortcut(SortShortcut)
    /// Sort what was taken on this day.
    case day(Date)
}

/// Holding the Sort button offers these, in this order. Android equivalent: `SortShortcut`.
enum SortShortcut: String, CaseIterable, Identifiable {
    case shuffle, screenshots, videos, favorites
    var id: String { rawValue }

    var title: String {
        switch self {
        case .shuffle: return "Shuffle"
        case .screenshots: return "Screenshots"
        case .videos: return "Videos"
        case .favorites: return "Favorites"
        }
    }

    var icon: String {
        switch self {
        case .shuffle: return "shuffle"
        case .screenshots: return "camera.viewfinder"
        case .videos: return "video.fill"
        case .favorites: return "heart.fill"
        }
    }

    /// Where the bubble sits, from the Sort button's center: a small arc above it.
    var offset: CGSize {
        switch self {
        case .shuffle: return CGSize(width: -104, height: -96)
        case .screenshots: return CGSize(width: -40, height: -150)
        case .videos: return CGSize(width: 40, height: -150)
        case .favorites: return CGSize(width: 104, height: -96)
        }
    }

    /// The bubble under a finger at `point`, measured from the Sort button's center.
    static func at(_ point: CGPoint) -> SortShortcut? {
        allCases.first { hypot(point.x - $0.offset.width, point.y - $0.offset.height) < 34 }
    }
}

/// A random order that stays put while scrolling. Each item gets a fixed rank from the seed,
/// so removing one never reorders the rest. Same method as Android `shuffleRank` (SplitMix64).
enum Shuffle {
    static func rank(_ id: String, seed: Int) -> UInt64 {
        // FNV-1a: unlike Swift's own hash, it gives the same value on every launch.
        var key: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in id.utf8 { key = (key ^ UInt64(byte)) &* 0x100_0000_01b3 }
        var z = key &+ UInt64(bitPattern: Int64(seed)) &* 0x9e37_79b9_7f4a_7c15
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }

    static func apply<Item>(_ items: [Item], seed: Int, id: (Item) -> String) -> [Item] {
        items.map { (rank: rank(id($0), seed: seed), item: $0) }
            .sorted { $0.rank < $1.rank }
            .map(\.item)
    }

    static func newSeed() -> Int { Int.random(in: 1...Int.max) }
}

/// Orders items by file size. Equal sizes keep their order, and items without a known size come last either way.
enum SizeOrder {
    static func apply<Item>(_ items: [Item], largestFirst: Bool, size: (Item) -> Int64?) -> [Item] {
        let sized = items.enumerated().map { (place: $0.offset, size: size($0.element), item: $0.element) }
        return sized.sorted { first, second in
            guard first.size != second.size else { return first.place < second.place }
            guard let a = first.size else { return false }
            guard let b = second.size else { return true }
            return largestFirst ? a > b : a < b
        }
        .map(\.item)
    }
}

/// Sliding a finger along the tab bar. Android equivalent: `TabSlide`.
enum TabSlide {
    /// Where `x` falls on a bar this wide, in tabs: 0 is the middle of the first one.
    static func position(at x: CGFloat, width: CGFloat, count: Int) -> Double {
        guard width > 0, count > 0 else { return 0 }
        return min(max(Double(x / width) * Double(count) - 0.5, 0), Double(count - 1))
    }

    /// Icons grow as the finger passes over them.
    static func scale(tab: Int, finger: Double?) -> Double {
        guard let finger else { return 1 }
        return 1 + 0.2 * max(0, 1 - abs(Double(tab) - finger))
    }
}

/// Decides when the tab bar steps aside: away while scrolling down, back when scrolling up or at the top.
struct TabBarScrollTracker {
    private static let travel: CGFloat = 24
    private var anchor: CGFloat = 0
    private var last: CGFloat = 0

    /// `offset` is how far the content has scrolled from the top. Nil means no change.
    mutating func isBarShown(at offset: CGFloat) -> Bool? {
        defer { last = offset }
        if offset <= 10 {
            anchor = offset
            return true
        }
        let turnedAround = (offset - last) * (last - anchor) < 0
        if turnedAround { anchor = last }
        if offset - anchor > Self.travel { return false }
        if anchor - offset > Self.travel { return true }
        return nil
    }
}
