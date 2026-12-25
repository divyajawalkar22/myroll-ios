import Foundation

/// The onboarding's screens, in order. Android has one more, "Manage media": a permission iOS doesn't have.
enum OnboardingStep: Int, CaseIterable, Sendable {
    case hook, mission, practice, tour, access, roll, unlock

    /// How many of the bars at the top are lit.
    var litBars: Int { rawValue + 1 }
}

/// What the person wants from MyRoll. The first pick decides which tab opens afterwards.
enum Mission: String, CaseIterable, Identifiable, Sendable {
    case cleanUp, relive, findAnything, getOrganized
    var id: String { rawValue }

    var label: String {
        switch self {
        case .cleanUp: return "Clean up"
        case .relive: return "Relive"
        case .findAnything: return "Find anything"
        case .getOrganized: return "Get organized"
        }
    }

    var icon: String {
        switch self {
        case .cleanUp: return ProFeature.cleanup.icon
        case .relive: return ProFeature.memories.icon
        case .findAnything: return ProFeature.search.icon
        case .getOrganized: return "square.grid.2x2"
        }
    }

    var startTab: AppTab {
        switch self {
        case .cleanUp: return .sort
        case .relive: return .home
        case .findAnything: return .search
        case .getOrganized: return .albums
        }
    }
}

/// Which onboarding screen is open, and where it leads. Android equivalent: `MyRollOnboarding`.
struct OnboardingFlow: Equatable, Sendable {
    /// Set once this onboarding was finished. A new name, so people who saw the old guide see this one once.
    static let seenKey = "hasSeenOnboardingV2"

    private(set) var step = OnboardingStep.hook
    private(set) var missions: [Mission] = []

    var canGoBack: Bool { step != .hook }

    mutating func toggle(_ mission: Mission) {
        if let index = missions.firstIndex(of: mission) {
            missions.remove(at: index)
        } else {
            missions.append(mission)
        }
    }

    /// The next screen, or nil when this was the last one. Photo access that was already given isn't asked for,
    /// and someone who owns Pro doesn't see the Pro page.
    func next(canRead: Bool, isPro: Bool) -> OnboardingStep? {
        switch step {
        case .hook: return .mission
        case .mission: return .practice
        case .practice: return .tour
        case .tour: return canRead ? .roll : .access
        case .access: return .roll
        case .roll: return isPro ? nil : .unlock
        case .unlock: return nil
        }
    }

    func previous(canRead: Bool) -> OnboardingStep? {
        if step == .roll && canRead { return .tour }
        return OnboardingStep(rawValue: step.rawValue - 1)
    }

    mutating func open(_ step: OnboardingStep) { self.step = step }

    /// Search is Pro. Without it, Home opens instead.
    func startTab(isPro: Bool) -> AppTab {
        let tab = missions.first?.startTab ?? .sort
        return tab == .search && !isPro ? .home : tab
    }
}

/// What the practice round teaches, in order.
enum PracticeTask: Int, CaseIterable, Sendable {
    case swipeUp, trash, undo, favorite, move

    var hint: String {
        switch self {
        case .swipeUp: return "Swipe up"
        case .trash: return "Swipe left to trash"
        case .undo: return "Swipe right to undo"
        case .favorite: return "Tap Favorite"
        case .move: return "Tap Move, pick an album"
        }
    }

    var icon: String {
        switch self {
        case .swipeUp: return "chevron.up"
        case .trash: return "chevron.left"
        case .undo: return "chevron.right"
        case .favorite: return "heart.fill"
        case .move: return "folder"
        }
    }
}

/// The practice round on sample photos. Android equivalent: the state in `PracticeRound`.
struct PracticeRound: Equatable, Sendable {
    enum Direction: Sendable { case vertical, horizontal }

    let photoCount: Int
    /// Nil once every task is done.
    private(set) var task: PracticeTask? = .swipeUp
    /// Counts on past the last photo; the photos then start again.
    private(set) var index = 0
    private(set) var favorites: Set<Int> = []
    private(set) var lastTrashed: Int?

    init(photoCount: Int) { self.photoCount = photoCount }

    var isFinished: Bool { task == nil }
    var canUndo: Bool { lastTrashed != nil }
    var photo: Int { index % photoCount }
    var nextPhoto: Int { (index + 1) % photoCount }
    var isFavorite: Bool { favorites.contains(photo) }

    /// Only the gesture being taught moves the photo.
    func allows(_ direction: Direction) -> Bool {
        switch task {
        case .swipeUp: return direction == .vertical
        case .trash, .undo: return direction == .horizontal
        case .favorite, .move, nil: return false
        }
    }

    mutating func swipeUp() {
        index += 1
        lastTrashed = nil
        complete(.swipeUp)
    }

    mutating func trash() {
        lastTrashed = index
        index += 1
        complete(.trash)
    }

    mutating func undo() {
        guard let lastTrashed else { return }
        index = lastTrashed
        self.lastTrashed = nil
        complete(.undo)
    }

    mutating func toggleFavorite() {
        if favorites.remove(photo) == nil { favorites.insert(photo) }
    }

    /// The photo left the screen after Favorite or Move.
    mutating func leave(completing done: PracticeTask) {
        index += 1
        complete(done)
    }

    private mutating func complete(_ done: PracticeTask) {
        if task == done { task = PracticeTask(rawValue: done.rawValue + 1) }
    }
}

/// Which tabs were tapped in the tour.
struct TabTourProgress: Equatable, Sendable {
    private(set) var selected = AppTab.home
    private(set) var seen: Set<AppTab> = [.home]

    /// The tab that pulses.
    var next: AppTab? { AppTab.allCases.first { !seen.contains($0) } }
    var hasSeenAll: Bool { next == nil }

    mutating func select(_ tab: AppTab) {
        selected = tab
        seen.insert(tab)
    }
}

/// The person's library in numbers. Android equivalent: `LibrarySummary`.
struct RollSummary: Equatable, Sendable {
    struct Entry: Sendable {
        let isVideo: Bool
        let isScreenshot: Bool
        let date: Date?
    }

    let photos: Int
    let videos: Int
    let screenshots: Int
    /// Nil when iOS hides the albums, because only selected photos are shared.
    let albums: Int?
    let oldestYear: Int?

    init(entries: [Entry], albums: Int?, calendar: Calendar = .current) {
        var videos = 0, screenshots = 0
        var oldest: Date?
        for entry in entries {
            if entry.isVideo { videos += 1 } else if entry.isScreenshot { screenshots += 1 }
            // A broken camera clock can say 1970 or earlier.
            if let date = entry.date, date.timeIntervalSince1970 > 0, date < oldest ?? .distantFuture { oldest = date }
        }
        photos = entries.count - videos
        self.videos = videos
        self.screenshots = screenshots
        self.albums = albums
        oldestYear = oldest.map { calendar.component(.year, from: $0) }
    }

    var isEmpty: Bool { photos + videos == 0 }
}
