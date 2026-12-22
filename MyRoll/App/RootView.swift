import SwiftUI

/// App start, matching Android `MainActivity`: splash → demo guide (first launch) → photo access → tabs.
struct RootView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @AppStorage("hasLaunchedBefore") private var hasLaunchedBefore = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSplash = true
    @State private var identity = IdentityKeeper()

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
            } else if !library.canRead {
                PermissionLandingView()
                    .transition(.opacity)
            } else {
                MainTabView()
                    .transition(.opacity)
            }
        }
        .foregroundStyle(Palette.softWhite)
        .onChange(of: scenePhase) {
            // The user may have changed photo access in iOS Settings.
            if scenePhase == .active { library.refreshAccessStatus() }
        }
        .task(id: library.revision) { await identity.sync(library: library, metadata: metadata) }
    }
}

/// Five tabs with MyRoll's own bottom bar (icons only, lime dot under the selected tab).
/// Every tab stays alive so scroll positions and state are kept when switching.
struct MainTabView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        ZStack(alignment: .bottom) {
            ForEach(AppTab.allCases) { tab in
                tabContent(tab)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if tab != .sort && !router.hidesTabBar { Color.clear.frame(height: MyRollTabBar.height) }
                    }
                    .opacity(router.selectedTab == tab ? 1 : 0)
                    .allowsHitTesting(router.selectedTab == tab)
                    .accessibilityHidden(router.selectedTab != tab)
            }
            if !router.hidesTabBar {
                MyRollTabBar()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: router.hidesTabBar)
    }

    @ViewBuilder
    private func tabContent(_ tab: AppTab) -> some View {
        switch tab {
        case .home: HomeView()
        case .sort: SortView()
        case .search: SearchView()
        case .albums: AlbumsView()
        case .you: YouView()
        }
    }
}

/// Android `SortBottomNavigation`: 52pt, icons only, 12x3 lime capsule under the selected icon.
struct MyRollTabBar: View {
    static let height: CGFloat = 52
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let selected = router.selectedTab == tab
                Button {
                    if !selected { Haptics.tick() }
                    router.selectedTab = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(selected ? Palette.softWhite : Palette.muted.opacity(0.75))
                            .frame(height: 26)
                        Capsule()
                            .fill(selected ? Palette.lime : .clear)
                            .frame(width: 12, height: 3)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityIdentifier("tab-\(tab.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .frame(height: Self.height)
        .background(Palette.ink.opacity(0.85).ignoresSafeArea(edges: .bottom))
    }
}
