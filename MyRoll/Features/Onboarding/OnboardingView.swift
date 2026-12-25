import SwiftUI

/// First-run onboarding: hook, mission, practice round, tab tour, photo access, the person's own roll in
/// numbers, and MyRoll Pro. Android equivalent: `MyRollOnboarding`.
struct OnboardingView: View {
    /// Gets the tab to open.
    let onFinished: (AppTab) -> Void

    @Environment(PhotoLibrary.self) private var library
    @Environment(ProStore.self) private var pro
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flow = OnboardingFlow()
    /// 1 when going on, -1 when going back. Decides from which side screens come.
    @State private var direction: CGFloat = 1
    @State private var isFinished = false

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let frame = OnboardingFrame(width: geo.size.width + insets.leading + insets.trailing,
                                        height: geo.size.height + insets.top + insets.bottom,
                                        top: insets.top, bottom: insets.bottom)
            ZStack {
                Palette.ink.ignoresSafeArea()
                if flow.step == .unlock {
                    ProPage(onContinueFree: finish)
                        .transition(turn(frame.width))
                } else {
                    Color.clear
                        .overlay {
                            screen
                                .frame(width: frame.width, height: frame.height)
                                .clipped()
                        }
                        .ignoresSafeArea()
                        .id(flow.step)
                        .transition(turn(frame.width))
                }
            }
            .overlay(alignment: .leading) {
                if flow.canGoBack { backEdge }
            }
            .environment(\.onboardingFrame, frame)
            .environment(\.staysStill, reduceMotion || Self.isStillForTests)
        }
        .accessibilityAction(.escape) { goBack() }
        // Buying or restoring Pro ends onboarding. "You're Pro." then shows over the app.
        .onChange(of: pro.isPro) {
            if pro.isPro, flow.step == .unlock { finish() }
        }
        .onDisappear { SampleImageLoader.shared.clear() }
    }

    /// Xcode's UI tests wait until nothing moves, which never happens here without this.
    private static var isStillForTests: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "onboardingStill") == "YES"
        #else
        return false
        #endif
    }

    @ViewBuilder
    private var screen: some View {
        switch flow.step {
        case .hook: HookStep { goOn(from: .hook) }
        case .mission: MissionStep(selected: flow.missions, onToggle: { flow.toggle($0) }, onContinue: { goOn(from: .mission) })
        case .practice: PracticeStep { goOn(from: .practice) }
        case .tour: TabTourStep { goOn(from: .tour) }
        case .access: AccessStep(onGranted: { goOn(from: .access) }, onNotNow: finish)
        case .roll: RollStep { goOn(from: .roll) }
        case .unlock: EmptyView()
        }
    }

    // MARK: Moving between screens

    private func turn(_ width: CGFloat) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .offset(x: width / 4 * direction).combined(with: .opacity),
            removal: .offset(x: -width / 4 * direction).combined(with: .opacity)
        )
    }

    /// `step` is the screen that asked, so a second tap during the change does nothing.
    private func goOn(from step: OnboardingStep) {
        guard flow.step == step else { return }
        guard let next = flow.next(canRead: library.canRead, isPro: pro.isPro) else { return finish() }
        open(next, from: step, direction: 1)
    }

    private func goBack() {
        guard let previous = flow.previous(canRead: library.canRead) else { return }
        open(previous, from: flow.step, direction: -1)
    }

    private func open(_ next: OnboardingStep, from step: OnboardingStep, direction: CGFloat) {
        self.direction = direction
        // One moment later, so the screen that leaves already knows its new direction.
        Task {
            guard flow.step == step else { return }
            withAnimation(Motion.standard(0.36)) { flow.open(next) }
        }
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        onFinished(flow.startTab(isPro: pro.isPro))
    }

    /// iOS has no back button like Android's, so a swipe from the left edge goes back.
    private var backEdge: some View {
        Color.clear
            .frame(width: 18)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12).onEnded { value in
                    if value.translation.width > 50, value.translation.width > abs(value.translation.height) { goBack() }
                }
            )
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

// MARK: - 1. Hook

/// A wall of photos fills the screen, then gathers into a small phone that is already scrolling them as a feed.
/// Android equivalent: `HookScreen`.
private struct HookStep: View {
    let onNext: () -> Void

    @Environment(\.staysStill) private var staysStill
    @State private var gather = 0.0
    @State private var late = 0.0
    @State private var page = 0

    var body: some View {
        HookStage(gather: staysStill ? 1 : gather, late: staysStill ? 1 : late, page: $page, onNext: onNext)
            .task { await play() }
    }

    private func play() async {
        guard !staysStill else { return }
        try? await Task.sleep(nanoseconds: 450_000_000)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.glide(1.9)) { gather = 1 }
        try? await Task.sleep(nanoseconds: 1_900_000_000)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.standard(0.5)) { late = 1 }
        try? await Task.sleep(nanoseconds: 500_000_000)
        // The phone keeps scrolling on its own, like a feed left running.
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 1_900_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.glide(0.52)) { page += 1 }
            try? await Task.sleep(nanoseconds: 520_000_000)
        }
    }
}

private struct HookStage: View, Animatable {
    /// 0: the wall fills the screen. 1: the phone has settled.
    var gather: Double
    /// The title and the button arriving.
    var late: Double
    @Binding var page: Int
    let onNext: () -> Void

    @Environment(\.onboardingFrame) private var frame

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(gather, late) }
        set {
            gather = newValue.first
            late = newValue.second
        }
    }

    var body: some View {
        let g = CGFloat(gather)
        // Android's phone is 220 of 390 wide and 424 of 844 high.
        let phoneWidth: CGFloat = frame.width * (1 - g * 0.436)
        let phoneHeight: CGFloat = frame.height * (1 - g * 0.498)
        let shape = RoundedRectangle(cornerRadius: 34 * g)
        ZStack(alignment: .topLeading) {
            Palette.ink

            // Behind the phone: the same wall, dim.
            if gather > 0 {
                DriftingWall(corner: 12).opacity(0.32 * gather).transition(.identity)
                RadialGradient(stops: [
                    .init(color: Palette.ink.opacity(0.2), location: 0), .init(color: Palette.ink.opacity(0.85), location: 0.62),
                    .init(color: Palette.ink.opacity(0.85), location: 1),
                ], center: UnitPoint(x: 0.5, y: 0.46), startRadius: 0, endRadius: hypot(frame.width / 2, frame.height * 0.54))
                    .opacity(gather)
                    .transition(.identity)
            }

            HookFeed(page: $page)
                .overlay {
                    if gather < 1 {
                        DriftingWall(corner: 8)
                            .background(Palette.ink)
                            .opacity(1 - Motion.clamp((gather - 0.55) / 0.4))
                            .transition(.identity)
                    }
                }
                .frame(width: phoneWidth, height: phoneHeight)
                .background(Palette.panel)
                .clipShape(shape)
                .overlay { shape.strokeBorder(Palette.panelRaised, lineWidth: 6 * g) }
                .offset(x: (frame.width - phoneWidth) / 2, y: frame.height * 196 / 844 * g)
                .allowsHitTesting(gather >= 1)
                .accessibilityHidden(true)

            OnboardingProgress(step: .hook).opacity(late)

            TightTitle(text: "Your roll,\nas a feed.", size: 30, lineHeight: 32, alignment: .center)
                .frame(maxWidth: .infinity)
                .padding(.top, max(frame.height * 92 / 844, frame.top + 30))
                .opacity(late)
                .offset(y: (1 - CGFloat(late)) * 16)

            VoltButton(title: "Let’s go", isEnabled: late > 0.5, action: onNext)
                .accessibilityIdentifier("onboarding-start")
                .padding(.horizontal, 22)
                .padding(.bottom, frame.bottom + 32)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .opacity(late)
                .offset(y: (1 - CGFloat(late)) * 16)
        }
    }
}

/// Full-size photos that scroll one at a time, by themselves or with a swipe.
private struct HookFeed: View {
    private static let photos: [SampleImage] = [.dogTulips, .catBench, .deer, .candles, .lakeTrail, .peak]

    @Binding var page: Int
    @State private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            ZStack {
                ForEach(max(page - 1, 0)...(page + 1), id: \.self) { index in
                    SamplePhoto(photo: Self.photos[index % Self.photos.count], width: 1080)
                        .frame(width: geo.size.width, height: height)
                        .offset(y: CGFloat(index - page) * height + drag)
                        .transition(.identity)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { drag = $0.translation.height }
                    .onEnded { value in
                        let moved = value.translation.height
                        withAnimation(Motion.glide(0.3)) {
                            drag = 0
                            if moved < -height * 0.2 {
                                page += 1
                            } else if moved > height * 0.2, page > 0 {
                                page -= 1
                            }
                        }
                    }
            )
        }
    }
}

// MARK: - 2. Mission

/// Four photo tiles; pick one or more. Android equivalent: `MissionScreen`.
private struct MissionStep: View {
    let selected: [Mission]
    let onToggle: (Mission) -> Void
    let onContinue: () -> Void

    @Environment(\.onboardingFrame) private var frame

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingTopBar(step: .mission, onSkip: onContinue)
            VStack(alignment: .leading, spacing: 10) {
                TightTitle(text: "What’s the\nmission?", size: 30, lineHeight: 32)
                Text("Pick one or more.").scaledFont(15).foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 22)
            .padding(.top, 6)
            .padding(.bottom, 22)

            // The tiles fill the space between the title and the button.
            VStack(spacing: 10) {
                row(.cleanUp, .relive, delay: 0)
                row(.findAnything, .getOrganized, delay: 0.16)
            }
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)

            VoltButton(title: selected.isEmpty ? "Tap to pick" : "Continue", isEnabled: !selected.isEmpty, action: onContinue)
                .accessibilityIdentifier("mission-continue")
                .padding(.horizontal, 22)
                .padding(.top, 16)
                .padding(.bottom, frame.bottom + 28)
        }
    }

    private func row(_ first: Mission, _ second: Mission, delay: Double) -> some View {
        HStack(spacing: 10) {
            MissionTile(mission: first, isSelected: selected.contains(first)) { onToggle(first) }.riseAsTile(delay: delay)
            MissionTile(mission: second, isSelected: selected.contains(second)) { onToggle(second) }.riseAsTile(delay: delay + 0.08)
        }
    }
}

private struct MissionTile: View {
    let mission: Mission
    let isSelected: Bool
    let onToggle: () -> Void

    @Environment(\.staysStill) private var staysStill

    private var photo: SampleImage {
        switch mission {
        case .cleanUp: return .scarfCat
        case .relive: return .sunset
        case .findAnything: return .birthdayWall
        case .getOrganized: return .livingRoom
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24)
        Button {
            Haptics.tick()
            onToggle()
        } label: {
            SamplePhoto(photo: photo, width: 480)
                // Not picked: a little darker and paler.
                .saturation(isSelected ? 1 : 0.7)
                .colorMultiply(isSelected ? .white : Color(white: 0.8))
                .scaleEffect(isSelected ? 1.08 : 1)
                .animation(staysStill ? nil : Motion.glide(1.2), value: isSelected)
                .overlay {
                    LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: Palette.ink.opacity(0.9), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: mission.icon)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Palette.lime)
                            .frame(width: 34, height: 34)
                            .background(Palette.panel.opacity(0.7), in: Circle())
                        Text(mission.label)
                            .scaledFont(18, weight: .heavy)
                            .kerning(-0.4)
                            .foregroundStyle(Palette.softWhite)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .padding(14)
                }
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(Palette.lime, lineWidth: 3)
                        .opacity(isSelected ? 1 : 0)
                        .animation(.linear(duration: 0.25), value: isSelected)
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Palette.onLime)
                            .frame(width: 30, height: 30)
                            .background(Palette.lime, in: Circle())
                            .popCheck()
                            .padding(12)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityLabel(mission.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("mission-\(mission.rawValue)")
    }
}

/// Shrinks under the finger and springs back.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.31, dampingFraction: 0.5), value: configuration.isPressed)
    }
}
