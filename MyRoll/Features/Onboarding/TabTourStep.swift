import SwiftUI

/// Tap through the tab bar; each tab shows a preview of its screen on sample photos. Android equivalent: `TabTour`.
struct TabTourStep: View {
    let onFinished: () -> Void

    @Environment(\.onboardingFrame) private var frame
    @State private var tour = TabTourProgress()

    var body: some View {
        ZStack(alignment: .top) {
            Palette.ink
            ZStack {
                preview.id(tour.selected).transition(.opacity)
            }
            .frame(width: frame.width, height: frame.height)
            .clipped()
            .animation(.easeInOut(duration: 0.3), value: tour.selected)
            // The previews are pictures of screens, so their text keeps its size and VoiceOver skips it.
            .dynamicTypeSize(.large)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            LinearGradient(colors: [Palette.ink.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 40)
                .padding(.top, frame.top)
                .allowsHitTesting(false)
            OnboardingTopBar(step: .tour, onSkip: onFinished)

            ZStack {
                thisIs(tour.selected)
                    .id(tour.selected)
                    .transition(.asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity), removal: .opacity))
            }
            .animation(Motion.standard(0.22), value: tour.selected)
            .padding(.top, frame.top + 52)

            VStack(spacing: 0) {
                ZStack {
                    if tour.hasSeenAll {
                        continuePill.transition(.opacity)
                    } else {
                        tapEachTab.transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: tour.hasSeenAll)
                .frame(minHeight: 64)
                OnboardingTabBar(selected: tour.selected, next: tour.next, seen: tour.seen) { tour.select($0) }
            }
            .padding(.bottom, frame.bottom)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    @ViewBuilder
    private var preview: some View {
        switch tour.selected {
        case .home: HomePreview()
        case .search: SearchPreview()
        case .sort: SortPreview()
        case .albums: AlbumsPreview()
        case .you: YouPreview()
        }
    }

    private func thisIs(_ tab: AppTab) -> some View {
        HStack(spacing: 4) {
            Text("This is").scaledFont(15, weight: .semibold).foregroundStyle(Palette.muted)
            Text(tab.title).scaledFont(15, weight: .heavy).foregroundStyle(Palette.softWhite)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 40)
        .background(Palette.panel.opacity(0.92), in: Capsule())
        .overlay { Capsule().strokeBorder(Palette.softWhite.opacity(0.1)) }
        .accessibilityElement(children: .combine)
    }

    private var tapEachTab: some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.lime)
            Text("Tap each tab").foregroundStyle(Palette.softWhite)
            Text("\(tour.seen.count)/\(AppTab.allCases.count)").foregroundStyle(Palette.lime).padding(.leading, 2)
        }
        .scaledFont(15, weight: .heavy)
        .padding(.horizontal, 18)
        .frame(minHeight: 44)
        .background(Palette.panel.opacity(0.92), in: Capsule())
        .overlay { Capsule().strokeBorder(Palette.softWhite.opacity(0.1)) }
        .modifier(TourNudge())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tap each tab. \(tour.seen.count) of \(AppTab.allCases.count) seen.")
    }

    private var continuePill: some View {
        Button(action: onFinished) {
            HStack(spacing: 8) {
                Text("You know your way around").scaledFont(16, weight: .heavy).lineLimit(1).minimumScaleFactor(0.7)
                Image(systemName: "arrow.right").font(.system(size: 15, weight: .bold))
            }
            .foregroundStyle(Palette.onLime)
            .padding(.horizontal, 22)
            .frame(minHeight: 48)
            .background(Palette.lime, in: Capsule())
        }
        .buttonStyle(FlatButtonStyle())
        .accessibilityLabel("You know your way around. Continue")
        .accessibilityIdentifier("tour-continue")
        .pop()
        .padding(.horizontal, 16)
    }
}

/// Bobs up and down by 6 points.
private struct TourNudge: ViewModifier {
    func body(content: Content) -> some View {
        Loop { time in
            content.offset(y: -6 * CGFloat(Motion.swing(time, every: 0.8)))
        }
    }
}

/// Looks like the app's own bar, but only opens previews. `next` pulses; seen tabs get a dot.
struct OnboardingTabBar: View {
    let selected: AppTab
    var next: AppTab? = nil
    var seen: Set<AppTab> = []
    var onSelect: ((AppTab) -> Void)? = nil

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    if tab != selected { Haptics.tick() }
                    onSelect?(tab)
                } label: {
                    icon(tab)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FlatButtonStyle())
                .overlay { if tab == next { pulse } }
                .overlay(alignment: .top) {
                    if seen.contains(tab), tab != selected, tab != .sort {
                        Circle().fill(Palette.lime).frame(width: 7, height: 7).offset(x: 14, y: 10).allowsHitTesting(false)
                    }
                }
                .accessibilityLabel(tab.title)
                .accessibilityValue(seen.contains(tab) ? "Seen" : "")
                .accessibilityAddTraits(tab == selected ? .isSelected : [])
                .accessibilityIdentifier("tour-\(tab.rawValue)")
            }
        }
        .padding(.horizontal, 4)
        .frame(height: MyRollTabBar.pillHeight)
        .background(Palette.panel, in: Capsule())
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .accessibilityHidden(onSelect == nil)
    }

    @ViewBuilder
    private func icon(_ tab: AppTab) -> some View {
        if tab == .sort {
            Image(systemName: tab.icon)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(Palette.onLime)
                .frame(width: 42, height: 42)
                .background(Palette.lime, in: Circle())
        } else {
            Image(systemName: tab == selected ? tab.selectedIcon : tab.icon)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(Palette.softWhite)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if tab == selected {
                        Capsule().fill(Palette.panelRaised).padding(.horizontal, 4).padding(.vertical, 8)
                    }
                }
        }
    }

    private var pulse: some View {
        Loop { time in
            let ring = Motion.loop(time, every: 1.4)
            let side = 44 + 24 * CGFloat(ring)
            Circle().fill(Palette.lime.opacity(0.55 * (1 - ring))).frame(width: side, height: side)
        }
        .frame(width: 44, height: 44)
        .allowsHitTesting(false)
    }
}
