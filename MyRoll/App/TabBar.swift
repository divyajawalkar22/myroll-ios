import SwiftUI

/// Floating pill tab bar with icons only. Sort is the one lime action; holding it fans out shortcuts.
/// Android equivalent: `SortBottomNavigation`.
struct MyRollTabBar: View {
    static let pillHeight: CGFloat = 56
    /// Space screens keep free for the bar, including the gaps around it.
    static let height: CGFloat = pillHeight + 10

    @Environment(AppRouter.self) private var router
    @Environment(ProStore.self) private var pro
    @GestureState private var isTouching = false
    /// The finger, in tabs, while it slides.
    @State private var finger: Double?

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(Array(AppTab.allCases.enumerated()), id: \.element) { index, tab in
                    Group {
                        if tab == .sort {
                            SortTabButton().frame(maxWidth: .infinity)
                        } else {
                            TabBarItem(tab: tab)
                        }
                    }
                    .scaleEffect(TabSlide.scale(tab: index, finger: finger))
                }
            }
            .background(alignment: .leading) { highlight(width: geo.size.width) }
            // Beside the buttons' own touches, so taps and holding Sort work as before.
            .simultaneousGesture(slide(width: geo.size.width))
        }
        .padding(.horizontal, 4)
        .frame(height: Self.pillHeight)
        .background(Palette.panel, in: Capsule())
        .onChange(of: isTouching) {
            // Also runs when iOS cancels the touch.
            if !isTouching { endSlide() }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    /// The pill behind the open tab. It follows the finger, and springs to the tab when let go.
    private func highlight(width: CGFloat) -> some View {
        let tabs = AppTab.allCases
        let cell = width / CGFloat(tabs.count)
        let position = CGFloat(finger ?? Double(tabs.firstIndex(of: router.selectedTab) ?? 0))
        // It stretches a little between two tabs.
        let stretch = min(16, abs(position - position.rounded()) * 26)
        let pill = max(cell - 8 + stretch, 0)
        return Capsule()
            .fill(Palette.panelRaised)
            .frame(width: pill, height: Self.pillHeight - 16)
            .offset(x: cell * (position + 0.5) - pill / 2)
            .animation(finger == nil ? .spring(response: 0.35, dampingFraction: 0.78) : nil, value: position)
            .accessibilityHidden(true)
    }

    private func slide(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                // Holding Sort opened its shortcuts, so this touch belongs to them.
                guard !router.sortMenuOpen else { return }
                if finger == nil {
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    router.isSlidingTabs = true
                }
                let position = TabSlide.position(at: value.location.x, width: width, count: AppTab.allCases.count)
                finger = position
                cross(AppTab.allCases[Int(position.rounded())])
            }
            .onEnded { _ in
                guard let finger else { return }
                // Search waits for Pro.
                if AppTab.allCases[Int(finger.rounded())] == .search { pro.run(.search) {} }
                endSlide()
            }
    }

    /// Each tab opens as the finger reaches it.
    private func cross(_ tab: AppTab) {
        guard tab != router.selectedTab, tab != .search || pro.isPro else { return }
        Haptics.tick()
        router.selectedTab = tab
    }

    private func endSlide() {
        guard finger != nil else { return }
        finger = nil
        // A moment later, so the button under the finger doesn't count this as a tap.
        Task {
            try? await Task.sleep(nanoseconds: 60_000_000)
            router.isSlidingTabs = false
        }
    }
}

private struct TabBarItem: View {
    let tab: AppTab
    @Environment(AppRouter.self) private var router
    @Environment(ProStore.self) private var pro
    @State private var bounces = 0

    private var isSelected: Bool { router.selectedTab == tab }

    var body: some View {
        Button {
            guard !router.isSlidingTabs else { return }
            if !isSelected { Haptics.tick() }
            if tab == .search && !isSelected {
                pro.run(.search) { router.tap(tab) }
            } else {
                router.tap(tab)
            }
        } label: {
            icon
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.2), value: isSelected)
        .onChange(of: isSelected) { if isSelected && !router.isSlidingTabs { bounces += 1 } }
        .accessibilityLabel(tab.title)
        .accessibilityIdentifier("tab-\(tab.rawValue)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var icon: some View {
        if tab == .you {
            ProfileAvatar(size: 28)
                .overlay {
                    Circle().strokeBorder(Palette.softWhite, lineWidth: isSelected ? 1.5 : 0).padding(-2.5)
                }
        } else {
            // The bar has a fixed height, so its icons don't grow with the text size.
            Image(systemName: isSelected ? tab.selectedIcon : tab.icon)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(Palette.softWhite)
                .symbolEffect(.bounce, value: bounces)
        }
    }
}

/// Tap: open Sort, or shuffle again when already there. Hold: slide onto a shortcut and let go,
/// or let go and tap one.
private struct SortTabButton: View {
    private static let size = CGSize(width: 60, height: MyRollTabBar.pillHeight)

    @Environment(AppRouter.self) private var router
    @Environment(ProStore.self) private var pro
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isTouching = false
    @State private var touchStarted = false
    @State private var openedByThisTouch = false
    @State private var holdTask: Task<Void, Never>?
    @State private var hovered: SortShortcut?

    private var isSelected: Bool { router.selectedTab == .sort }

    var body: some View {
        Image(systemName: AppTab.sort.icon)
            .font(.system(size: 19, weight: .bold))
            .foregroundStyle(Palette.onLime)
            .frame(width: 42, height: 42)
            .background(Palette.lime, in: Circle())
            .scaleEffect(router.sortMenuOpen ? 1.15 : isTouching ? 0.86 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: isTouching)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: router.sortMenuOpen)
            .frame(width: Self.size.width, height: Self.size.height)
            .contentShape(Rectangle())
            .gesture(touch)
            .onChange(of: isTouching) {
                // Also runs when iOS cancels the touch, so a shortcut menu never opens later by itself.
                if !isTouching { endTouch() }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppTab.sort.title)
            .accessibilityIdentifier("tab-sort")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { router.tap(.sort) }
            .accessibilityActions {
                ForEach(SortShortcut.allCases) { shortcut in
                    Button(shortcut.title) { choose(shortcut) }
                }
            }
            .overlay {
                if router.sortMenuOpen { bubbles }
            }
    }

    private var bubbles: some View {
        ZStack {
            ForEach(SortShortcut.allCases) { shortcut in
                let isHovered = hovered == shortcut
                Button { choose(shortcut) } label: {
                    Image(systemName: shortcut.icon)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(isHovered ? Palette.onLime : Palette.softWhite)
                        .frame(width: 58, height: 58)
                        .background(isHovered ? Palette.lime : Palette.panelRaised, in: Circle())
                        .overlay(alignment: .bottom) {
                            Text(shortcut.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Palette.softWhite)
                                .fixedSize()
                                .offset(y: 21)
                        }
                }
                .buttonStyle(.plain)
                .scaleEffect(isHovered ? 1.15 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.5), value: isHovered)
                .offset(shortcut.offset)
                .accessibilityLabel(shortcut.title)
                .accessibilityIdentifier("sort-shortcut-\(shortcut.rawValue)")
            }
        }
        .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
    }

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                if !touchStarted { beginTouch() }
                // The finger is sliding along the bar: not a tap, and not a hold.
                if router.isSlidingTabs { holdTask?.cancel() }
                guard openedByThisTouch else { return }
                let now = shortcut(at: value.location)
                if now != hovered, now != nil { Haptics.tick() }
                hovered = now
            }
            .onEnded { value in
                let opened = openedByThisTouch
                endTouch()
                if opened {
                    if let chosen = shortcut(at: value.location) { choose(chosen) }
                } else if router.sortMenuOpen {
                    closeMenu()
                } else if !router.isSlidingTabs, hypot(value.translation.width, value.translation.height) < 24 {
                    if !isSelected { Haptics.tick() }
                    router.tap(.sort)
                }
            }
    }

    private func shortcut(at point: CGPoint) -> SortShortcut? {
        SortShortcut.at(CGPoint(x: point.x - Self.size.width / 2, y: point.y - Self.size.height / 2))
    }

    private func beginTouch() {
        touchStarted = true
        openedByThisTouch = false
        guard !router.sortMenuOpen else { return }
        holdTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            openedByThisTouch = true
            Haptics.press()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { router.sortMenuOpen = true }
        }
    }

    private func endTouch() {
        holdTask?.cancel()
        holdTask = nil
        touchStarted = false
        openedByThisTouch = false
        hovered = nil
    }

    private func choose(_ shortcut: SortShortcut) {
        closeMenu()
        if shortcut == .screenshots {
            pro.run(.cleanup) { router.open(shortcut) }
        } else {
            router.open(shortcut)
        }
    }

    private func closeMenu() {
        withAnimation(.easeOut(duration: 0.15)) { router.sortMenuOpen = false }
    }
}

// MARK: - Screens under the bar

/// The main scroll view of a tab. Hides the bar while scrolling down, and goes back to the top
/// when the tab is tapped again.
struct TabScrollView<Content: View>: View {
    let tab: AppTab
    @ViewBuilder let content: () -> Content
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                content()
                    .id("top")
                    .hidesTabBarOnScroll()
            }
            .onChange(of: router.retaps[tab]) {
                withAnimation { proxy.scrollTo("top", anchor: .top) }
            }
        }
    }
}

private struct HidesTabBarOnScroll: ViewModifier {
    /// A class, so following the scroll position doesn't redraw the screen.
    private final class ScrollState {
        var tracker = TabBarScrollTracker()
        var top: CGFloat?
    }

    let isEnabled: Bool
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var state = ScrollState()

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { geo in
                let y = geo.frame(in: .global).minY
                Color.clear
                    .onAppear { if state.top == nil { state.top = y } }
                    .onChange(of: y) { follow(y) }
            }
        }
    }

    private func follow(_ y: CGFloat) {
        // VoiceOver users need the bar to stay where it is.
        guard isEnabled, !voiceOverEnabled, let top = state.top,
              let isShown = state.tracker.isBarShown(at: top - y), router.barScrolledAway == isShown else { return }
        router.barScrolledAway = !isShown
    }
}

private struct TabRoot: ViewModifier {
    let tab: AppTab
    @Binding var path: NavigationPath
    @Environment(AppRouter.self) private var router
    @Environment(PhotoLibrary.self) private var library

    func body(content: Content) -> some View {
        content
            .onChange(of: router.retaps[tab]) {
                if !path.isEmpty {
                    path = NavigationPath()
                } else if tab == .home {
                    library.refresh()
                }
            }
            .onChange(of: path.count) { router.barScrolledAway = false }
    }
}

extension View {
    /// Put on the content inside a scroll view.
    func hidesTabBarOnScroll(_ isEnabled: Bool = true) -> some View {
        modifier(HidesTabBarOnScroll(isEnabled: isEnabled))
    }

    /// Put on a tab's `NavigationStack`: tapping the tab again goes back to its first screen.
    func tabRoot(_ tab: AppTab, path: Binding<NavigationPath>) -> some View {
        modifier(TabRoot(tab: tab, path: path))
    }
}
