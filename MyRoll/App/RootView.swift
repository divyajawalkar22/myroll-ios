import SwiftUI

/// App start, matching Android `MainActivity`: onboarding (first launch) → photo access → tabs.
struct RootView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(ProStore.self) private var pro
    @Environment(AppRouter.self) private var router
    @AppStorage(OnboardingFlow.seenKey) private var hasSeenOnboarding = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var identity = IdentityKeeper()
    /// The user refused photo access and chose to look around anyway. Asked again on the next launch.
    @State private var browsesWithoutAccess = false

    var body: some View {
        ZStack {
            Palette.ink.ignoresSafeArea()
            if !hasSeenOnboarding {
                OnboardingView { tab in
                    router.selectedTab = tab
                    withAnimation {
                        // Without access here, the user just chose "Not now".
                        browsesWithoutAccess = !library.canRead
                        hasSeenOnboarding = true
                    }
                }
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
        .systemFeatures()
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
    /// The tab the user last stayed on. Sliding past Sort isn't leaving it.
    @State private var settledTab: AppTab?
    /// A tab that was just chosen eases in from the side it sits on.
    @State private var entered = 1.0
    @State private var enterFrom: CGFloat = 1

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
            .opacity(0.35 + 0.65 * entered)
            .offset(x: (1 - entered) * enterFrom * 70)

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
        .onAppear { settledTab = router.selectedTab }
        .onChange(of: router.selectedTab) { previous, now in
            enter(now, from: previous)
            settle()
        }
        .onChange(of: router.isSlidingTabs) { settle() }
        .sheet(item: $recap) { SessionRecapSheet(recap: $0) }
    }

    private func settle() {
        guard !router.isSlidingTabs, settledTab != router.selectedTab else { return }
        if settledTab == .sort { recap = router.sortSession.takeRecap(in: library) }
        settledTab = router.selectedTab
    }

    private func enter(_ tab: AppTab, from previous: AppTab) {
        guard !reduceMotion, let new = AppTab.allCases.firstIndex(of: tab), let old = AppTab.allCases.firstIndex(of: previous) else { return }
        enterFrom = new > old ? 1 : -1
        entered = 0
        // In the next moment, so the start is drawn first.
        Task { withAnimation(.easeOut(duration: 0.2)) { entered = 1 } }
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
