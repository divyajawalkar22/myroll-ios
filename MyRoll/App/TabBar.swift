import SwiftUI

/// Floating pill tab bar with icons only. Sort is the one lime action; holding it fans out shortcuts.
/// Android equivalent: `SortBottomNavigation`.
struct MyRollTabBar: View {
    static let pillHeight: CGFloat = 56
    /// Space screens keep free for the bar, including the gaps around it.
    static let height: CGFloat = pillHeight + 10

    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                if tab == .sort {
                    SortTabButton().frame(maxWidth: .infinity)
                } else {
                    TabBarItem(tab: tab)
                }
            }
        }
        .padding(.horizontal, 4)
        .frame(height: Self.pillHeight)
        .background(Palette.panel, in: Capsule())
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }
}

private struct TabBarItem: View {
    let tab: AppTab
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var iconScale: CGFloat = 1

    private var isSelected: Bool { router.selectedTab == tab }

    var body: some View {
        Button {
            if !isSelected { Haptics.tick() }
            router.tap(tab)
        } label: {
            icon
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    Capsule()
                        .fill(Palette.panelRaised)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 8)
                        .opacity(isSelected ? 1 : 0)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.2), value: isSelected)
        .onChange(of: isSelected) { if isSelected { bounce() } }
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
                .scaleEffect(iconScale)
        }
    }

    /// A plain resize instead of `symbolEffect(.bounce)`: the symbol effect makes iOS prepare
    /// graphics code on the main thread the first time, which can hold up the tap.
    private func bounce() {
        guard !reduceMotion else { return }
        withAnimation(.easeOut(duration: 0.1)) {
            iconScale = 1.15
        } completion: {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { iconScale = 1 }
        }
    }
}

/// Tap: open Sort, or shuffle again when already there. Hold: slide onto a shortcut and let go,
/// or let go and tap one.
private struct SortTabButton: View {
    private static let size = CGSize(width: 60, height: MyRollTabBar.pillHeight)

    @Environment(AppRouter.self) private var router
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
                    Button(shortcut.title) { router.open(shortcut) }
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
                } else if hypot(value.translation.width, value.translation.height) < 24 {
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
        router.open(shortcut)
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
