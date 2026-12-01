import SwiftUI

struct RootView: View {
    @Environment(PhotoLibrary.self) private var library
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Palette.ink.ignoresSafeArea()
            if !library.canRead {
                PermissionLandingView()
            } else if !hasSeenOnboarding {
                OnboardingView { hasSeenOnboarding = true }
            } else {
                MainTabView()
            }
        }
        .foregroundStyle(Palette.softWhite)
        .onChange(of: scenePhase) {
            // The user may have changed photo access in iOS Settings.
            if scenePhase == .active { library.refreshAccessStatus() }
        }
    }
}

struct MainTabView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.selectedTab) {
            HomeView()
                .tabItem { Label(AppTab.home.title, systemImage: AppTab.home.icon) }
                .tag(AppTab.home)
            SortView()
                .tabItem { Label(AppTab.sort.title, systemImage: AppTab.sort.icon) }
                .tag(AppTab.sort)
            SearchView()
                .tabItem { Label(AppTab.search.title, systemImage: AppTab.search.icon) }
                .tag(AppTab.search)
            AlbumsView()
                .tabItem { Label(AppTab.albums.title, systemImage: AppTab.albums.icon) }
                .tag(AppTab.albums)
            YouView()
                .tabItem { Label(AppTab.you.title, systemImage: AppTab.you.icon) }
                .tag(AppTab.you)
        }
    }
}
