import SwiftUI

/// App start, matching Android `MainActivity`: splash → demo guide (first launch) → photo access → tabs.
struct RootView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(ProStore.self) private var pro
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @AppStorage("hasLaunchedBefore") private var hasLaunchedBefore = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSplash = true
    @State private var identity = IdentityKeeper()
    /// The user refused photo access and chose to look around anyway. Asked again on the next launch.
    @State private var browsesWithoutAccess = false

    var body: some View {
        ZStack {
            Palette.ink.ignoresSafeArea()
            if showSplash {
                SplashView(isFirstLaunch: !hasLaunchedBefore) {
                    hasLaunchedBefore = true
                    withAnimation(.easeOut(duration: 0.25)) { showSplash = false }
                }
                .transition(.opacity)
            } else if !hasSeenOnboarding {
                DemoGuideView { withAnimation { hasSeenOnboarding = true } }
                    .transition(.opacity)
            } else if !library.canRead && !browsesWithoutAccess {
                PermissionLandingView { withAnimation { browsesWithoutAccess = true } }
                    .transition(.opacity)
            } else if library.canRead && !library.hasLoaded {
                LoadingGalleryView()
                    .transition(.opacity)
            } else {
                MainTabView()
                    .cameraHost()
                    .proScreens()
                    .transition(.opacity)
            }
        }
        .foregroundStyle(Palette.softWhite)
        .onChange(of: scenePhase) {
            // The user may have changed photo access in iOS Settings.
            guard scenePhase == .active else { return }
            library.refreshAccessStatus()
            Task { await pro.refresh() }
        }
        .task { await pro.refresh() }
        .task(id: library.revision) { await identity.sync(library: library, metadata: metadata) }
    }
}

/// Five tabs with MyRoll's own floating bar.
/// Every tab stays alive so scroll positions and state are kept when switching.
struct MainTabView: View {
    @Environment(AppRouter.self) private var router
    @Environment(PhotoLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var recap: SessionRecap?

    private var showsBar: Bool { !router.hidesTabBar && !router.barScrolledAway }

    var body: some View {
        ZStack {
            ForEach(AppTab.allCases) { tab in
                tabContent(tab)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        // Stays reserved while the bar is scrolled away, so lists don't jump.
                        if tab != .sort { Color.clear.frame(height: MyRollTabBar.height) }
                    }
                    .opacity(router.selectedTab == tab ? 1 : 0)
                    .allowsHitTesting(router.selectedTab == tab)
                    .accessibilityHidden(router.selectedTab != tab || router.sortMenuOpen)
            }

            if router.sortMenuOpen {
                Palette.ink.opacity(0.62)
                    .ignoresSafeArea()
                    .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { router.sortMenuOpen = false } }
                    .accessibilityElement()
                    .accessibilityLabel("Close shortcuts")
                    .accessibilityAddTraits(.isButton)
            }

            VStack {
                Spacer()
                if showsBar {
                    MyRollTabBar()
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            // The keyboard covers the bar instead of pushing it up.
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .animation(.easeInOut(duration: 0.2), value: showsBar)
        .onChange(of: router.selectedTab) { previous, _ in
            if previous == .sort { recap = router.sortSession.takeRecap(in: library) }
        }
        .sheet(item: $recap) { SessionRecapSheet(recap: $0) }
    }

    @ViewBuilder
    private func tabContent(_ tab: AppTab) -> some View {
        if !library.canRead && tab != .you {
            PhotoAccessOffView()
        } else {
            switch tab {
            case .home: HomeView()
            case .sort: SortView()
            case .search: SearchView()
            case .albums: AlbumsView()
            case .you: YouView()
            }
        }
    }
}
