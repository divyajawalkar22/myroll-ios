import SwiftUI
import UIKit

@main
struct MyRollApp: App {
    @State private var library = PhotoLibrary()
    @State private var metadata = MetadataStore()
    @State private var router = AppRouter()

    init() {
        let navBar = UINavigationBarAppearance()
        navBar.configureWithOpaqueBackground()
        navBar.backgroundColor = UIColor(Palette.ink)
        navBar.shadowColor = .clear
        navBar.titleTextAttributes = [.foregroundColor: UIColor(Palette.softWhite)]
        navBar.largeTitleTextAttributes = [.foregroundColor: UIColor(Palette.softWhite)]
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
                .preferredColorScheme(.dark)
                .tint(Palette.lime)
                // Above this size, fixed-height controls would cut off their text.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }
}

/// App-wide navigation state.
@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .home
    /// Set when "Continue sorting" or "Sort this album" should open the Sort tab.
    var resumeSortRequested = false
    /// Album the Sort tab should be scoped to (Android's album chips).
    var sortScopeAlbumID: String?
    /// Hidden while the Sort viewer is in full-screen mode.
    var hidesTabBar = false

    init() {
        // CI screenshots launch the app with arguments like `-screenshotTab sort`.
        // Launch arguments arrive as strings, so they are converted here instead of being read directly.
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "screenshotTab"), let tab = AppTab(rawValue: raw) {
            selectedTab = tab
        }
        if let onboarding = defaults.string(forKey: "screenshotOnboardingSeen") {
            defaults.set(onboarding == "YES", forKey: "hasSeenOnboarding")
        }
        if defaults.string(forKey: "screenshotGridMode") == "YES" {
            defaults.set(true, forKey: "sortGridMode")
        } else if defaults.string(forKey: "screenshotTab") == "sort" {
            defaults.set(false, forKey: "sortGridMode")
        }
    }

    func continueSorting(albumID: String? = nil) {
        sortScopeAlbumID = albumID
        selectedTab = .sort
        resumeSortRequested = true
    }
}
