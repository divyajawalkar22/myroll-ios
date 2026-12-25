import SwiftUI
import UIKit

@main
struct MyRollApp: App {
    @State private var library = PhotoLibrary()
    @State private var metadata = MetadataStore()
    @State private var router = AppRouter()
    @State private var pro = ProStore()
    @State private var locked = LockedStore()

    init() {
        let navBar = UINavigationBarAppearance()
        navBar.configureWithOpaqueBackground()
        navBar.backgroundColor = UIColor(Palette.ink)
        navBar.shadowColor = .clear
        navBar.titleTextAttributes = [.foregroundColor: UIColor(Palette.softWhite)]
        UINavigationBar.appearance().standardAppearance = navBar
        UINavigationBar.appearance().scrollEdgeAppearance = navBar
        UINavigationBar.appearance().compactAppearance = navBar
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(metadata)
                .environment(router)
                .environment(pro)
                .environment(locked)
                .task { await locked.start(library: library, metadata: metadata) }
                .preferredColorScheme(.dark)
                .tint(Palette.lime)
                // Above this size, fixed-height controls would cut off their text.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }
}

struct SortPosition: Equatable {
    let item: MediaItem
    let index: Int
    let count: Int
    var progress: Double { count > 1 ? Double(index + 1) / Double(count) : 0 }
}

/// App-wide navigation state.
@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .sort {
        didSet { barScrolledAway = false }
    }
    /// What the Sort tab should do next. It clears this once done.
    var sortRequest: SortRequest?
    /// What the Sort tab shows (Android's album chips and shortcut lists).
    var sortScope = SortScope.all
    /// The shortcuts above the Sort button are open.
    var sortMenuOpen = false
    /// A finger is sliding along the tab bar.
    var isSlidingTabs = false
    /// Counts taps on a tab that is already open, so its screen can go back to the start.
    private(set) var retaps: [AppTab: Int] = [:]
    /// What the user did in the Sort tab, for undo and the recap.
    let sortSession = SortSession()
    /// Where the user is in the Sort tab, for Home's Continue circle.
    var sortPosition: SortPosition?
    /// Hidden while the Sort viewer is in full-screen mode.
    var hidesTabBar = false
    /// A widget tap that hasn't been opened yet.
    var widgetLink: WidgetLink?
    /// The photo or day from a widget that Home should open. It clears this once done.
    var homeRequest: WidgetLink?
    /// Goes up when an open viewer should close.
    var closesViewer = 0
    /// The camera covers the tabs.
    var isCameraOpen = false
    /// The bar steps aside while the user scrolls down a list.
    var barScrolledAway = false

    init() {
        // CI screenshots launch the app with arguments like `-screenshotTab sort`.
        // Launch arguments arrive as strings, so they are converted here instead of being read directly.
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "screenshotTab"), let tab = AppTab(rawValue: raw) {
            selectedTab = tab
        }
        if let onboarding = defaults.string(forKey: "screenshotOnboardingSeen") {
            defaults.set(onboarding == "YES", forKey: OnboardingFlow.seenKey)
        }
        if defaults.string(forKey: "screenshotGridMode") == "YES" {
            defaults.set(true, forKey: "sortGridMode")
        } else if defaults.string(forKey: "screenshotTab") == "sort" {
            defaults.set(false, forKey: "sortGridMode")
        }
        sortMenuOpen = defaults.string(forKey: "screenshotSortMenu") == "YES"
    }

    func continueSorting(albumID: String? = nil) {
        sortScope = albumID.map(SortScope.album) ?? .all
        selectedTab = .sort
        sortRequest = .resume
    }

    /// A tap on the tab bar.
    func tap(_ tab: AppTab) {
        guard tab == selectedTab else {
            selectedTab = tab
            return
        }
        barScrolledAway = false
        if tab == .sort {
            sortRequest = .shuffle
        } else {
            retaps[tab, default: 0] += 1
        }
    }

    func open(_ shortcut: SortShortcut) {
        selectedTab = .sort
        sortRequest = .shortcut(shortcut)
    }
}
