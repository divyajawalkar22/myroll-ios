import SwiftUI
import UIKit

@main
struct MyRollApp: App {
    @State private var library = PhotoLibrary()
    @State private var router = AppRouter()

    init() {
        let tabBar = UITabBarAppearance()
        tabBar.configureWithOpaqueBackground()
        tabBar.backgroundColor = UIColor(Palette.ink)
        UITabBar.appearance().standardAppearance = tabBar
        UITabBar.appearance().scrollEdgeAppearance = tabBar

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
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(Palette.lime)
        }
    }
}

/// App-wide navigation state.
@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .home
    /// Set when Home's "Continue sorting" should open the Sort viewer.
    var resumeSortRequested = false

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
        if defaults.string(forKey: "screenshotOpenViewer") == "YES" {
            selectedTab = .sort
            resumeSortRequested = true
        }
    }

    func continueSorting() {
        selectedTab = .sort
        resumeSortRequested = true
    }
}
