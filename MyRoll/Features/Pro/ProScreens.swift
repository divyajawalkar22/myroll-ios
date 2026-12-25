import SwiftUI

extension View {
    /// Lets Pro screens show over this one. Put it on the app and on every full-screen cover with Pro features.
    func proScreens() -> some View { modifier(ProPresenter()) }
}

private struct ProPresenter: ViewModifier {
    @Environment(ProStore.self) private var pro
    @State private var id = UUID()

    private var screen: ProStore.Screen? { pro.presenters.last == id ? pro.screen : nil }

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(screen != nil)
            .overlay {
                Group {
                    switch screen {
                    case .lock(let feature): ProLockView(feature: feature)
                    case .page: ProPage()
                    case .unlocked: ProUnlockedView()
                    case nil: EmptyView()
                    }
                }
                .foregroundStyle(Palette.softWhite)
                .transition(.opacity)
            }
            .animation(.easeOut(duration: 0.25), value: screen)
            .onAppear { pro.addPresenter(id) }
            .onDisappear { pro.removePresenter(id) }
    }
}

// MARK: - Lock

/// What a Pro feature shows without Pro. It sits over the screen the user was on, so their photo stays in view.
/// Android equivalent: `ProLockScreen`.
private struct ProLockView: View {
    let feature: ProFeature
    @Environment(ProStore.self) private var pro

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(stops: [
                .init(color: Palette.ink.opacity(0.55), location: 0), .init(color: Palette.ink.opacity(0.4), location: 0.3),
                .init(color: Palette.ink.opacity(0.9), location: 0.6), .init(color: Palette.ink, location: 0.85),
            ], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { pro.close() }
                .accessibilityHidden(true)

            GeometryReader { geo in
                PopIcon(name: feature.icon, size: 92)
                    .frame(maxWidth: .infinity)
                    .padding(.top, geo.size.height * 0.24)
            }
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 0) {
                ProTag()
                ProHeadline(text: feature.headline).padding(.top, 10)
                Text(feature.line).scaledFont(16, weight: .semibold).foregroundStyle(Palette.mutedWarm).padding(.top, 10).padding(.bottom, 24)
                BuyArea(title: "Unlock Pro", note: "unlocks everything")
                HStack {
                    QuietLink(title: "Not now", isStrong: true) { pro.close() }
                    QuietLink(title: "What’s in Pro") { pro.open(.page) }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { pro.close() }
    }
}

// MARK: - Pro page

/// A story of what Pro does, then Free vs Pro and questions. The price and one button stay at the bottom.
/// Android equivalent: `ProPage`.
struct ProPage: View {
    /// Set when this is the last onboarding step. "Continue free" then takes the place of the close button.
    var onContinueFree: (() -> Void)? = nil

    @Environment(ProStore.self) private var pro

    private var isOnboarding: Bool { onContinueFree != nil }

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            ScrollViewReader { proxy in
                ZStack(alignment: .bottom) {
                    ScrollView {
                        VStack(spacing: 0) {
                            ProStory(top: insets.top, isOnboarding: isOnboarding) { pro.close() }
                                .frame(height: geo.size.height + insets.top + insets.bottom)
                            ProDetails().id("details").padding(.bottom, 230 + insets.bottom)
                        }
                        .frame(width: geo.size.width)
                    }
                    .scrollIndicators(.hidden)
                    .ignoresSafeArea()
                    VStack(spacing: 0) {
                        BuyArea(title: isOnboarding ? "Continue with Pro" : "Unlock Pro", note: "no subscription")
                        HStack(spacing: 0) {
                            if let onContinueFree {
                                QuietLink(title: "Continue free", isStrong: true) {
                                    pro.close()
                                    onContinueFree()
                                }
                                .accessibilityIdentifier("pro-continue-free")
                            }
                            QuietLink(title: "What’s inside", icon: "chevron.down", isStrong: !isOnboarding, bobs: isOnboarding) {
                                withAnimation { proxy.scrollTo("details", anchor: .top) }
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 30)
                    .background {
                        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: Palette.ink, location: 0.3)], startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea()
                    }
                }
            }
        }
        .background(Palette.ink)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .modifier(ClosesOnEscape(isEnabled: !isOnboarding))
    }
}

/// VoiceOver's close gesture. In onboarding it goes back one step instead, which `OnboardingView` does.
private struct ClosesOnEscape: ViewModifier {
    let isEnabled: Bool
    @Environment(ProStore.self) private var pro

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.accessibilityAction(.escape) { pro.close() }
        } else {
            content
        }
    }
}

private struct ProStory: View {
    private struct Slide {
        let feature: ProFeature
        let label: String
        let words: String
        let photo: SampleImage
    }

    private static let seconds = 2.5
    private static let slides = [
        Slide(feature: .albums, label: "ALBUMS", words: "one flick.\nsorted.", photo: .lakeTrail),
        Slide(feature: .cleanup, label: "CLEANUP", words: "screenshots?\nbye.", photo: .leafKitten),
        Slide(feature: .memories, label: "MEMORIES", words: "years ago,\ntoday.", photo: .catPuddle),
    ]

    let top: CGFloat
    let isOnboarding: Bool
    let onClose: () -> Void

    @Environment(ProStore.self) private var pro
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.staysStill) private var staysStill
    @State private var index = 0
    @State private var progress = 0.0

    private var reduceMotion: Bool { systemReduceMotion || staysStill }

    var body: some View {
        let slide = Self.slides[index]
        ZStack {
            // An overlay, because a photo that fills the screen would otherwise make the page wider than it.
            Color.clear
                .overlay {
                    SamplePhoto(photo: slide.photo, width: 1080)
                        .id(index)
                        .transition(.push(from: .bottom))
                }
                .clipped()
            .animation(.easeInOut(duration: 0.52), value: index)
            .accessibilityHidden(true)

            LinearGradient(stops: [
                .init(color: Palette.ink.opacity(0.7), location: 0), .init(color: .clear, location: 0.2), .init(color: .clear, location: 0.4),
                .init(color: Palette.ink.opacity(0.75), location: 0.66), .init(color: Palette.ink, location: 0.88),
            ], startPoint: .top, endPoint: .bottom)

            VStack(spacing: 0) {
                if isOnboarding {
                    OnboardingBars(step: .unlock).padding(.horizontal, 20).padding(.top, 12)
                } else {
                    bars
                }
                HStack(spacing: 8) {
                    Text("myroll").scaledFont(20, weight: .black).kerning(-0.7)
                    ProTag()
                    Spacer()
                    Button("Restore") { Task { await pro.restore() } }
                        .scaledFont(13, weight: .bold)
                        .frame(minHeight: 48)
                        .padding(.trailing, isOnboarding ? 12 : 0)
                    if !isOnboarding {
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .frame(width: 34, height: 34)
                                .background(Palette.panel.opacity(0.6), in: Circle())
                                .frame(width: 48, height: 48)
                        }
                        .accessibilityLabel("Close")
                        .accessibilityIdentifier("pro-close")
                    }
                }
                .buttonStyle(.plain)
                .padding(.leading, 18)
                .padding(.trailing, 6)
                Spacer()
            }
            .padding(.top, top)

            rail

            if index == 0 && !reduceMotion {
                PassingIcon(name: slide.feature.icon).offset(y: -110).transition(.identity)
            }

            ZStack(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(slide.label).scaledFont(12, weight: .heavy).kerning(1.4).foregroundStyle(Palette.mutedWarm)
                    ProHeadline(text: slide.words)
                }
                .id(index)
                .transition(.opacity)
            }
            .animation(.easeInOut(duration: 0.3), value: index)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.leading, 20)
            .padding(.trailing, 84)
            .padding(.bottom, 230)
        }
        .task { await play() }
    }

    private func play() async {
        guard !reduceMotion else { return }
        while !Task.isCancelled {
            progress = 0
            try? await Task.sleep(nanoseconds: 30_000_000)
            withAnimation(.linear(duration: Self.seconds)) { progress = 1 }
            try? await Task.sleep(nanoseconds: UInt64(Self.seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            index = (index + 1) % Self.slides.count
        }
    }

    private var bars: some View {
        HStack(spacing: 4) {
            ForEach(Self.slides.indices, id: \.self) { slide in
                let part: Double = slide < index ? 1 : slide > index ? 0 : reduceMotion ? 1 : progress
                Capsule().fill(Palette.softWhite.opacity(0.3))
                    .overlay { Rectangle().fill(Palette.softWhite).scaleEffect(x: part, anchor: .leading) }
                    .clipShape(Capsule())
                    .frame(height: 3)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .accessibilityHidden(true)
    }

    /// The icon of the clip that is playing lights up.
    private var rail: some View {
        VStack(spacing: 22) {
            ForEach(Self.slides.indices, id: \.self) { slide in
                Image(systemName: Self.slides[slide].feature.icon)
                    .font(.system(size: 24, weight: .medium))
                    .frame(width: 30, height: 30)
                    .opacity(slide == index ? 1 : 0.45)
                    .scaleEffect(slide == index ? 1.14 : 1)
                    .animation(.spring(response: 0.35, dampingFraction: 0.5), value: index)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, 16)
        .offset(y: -20)
        .accessibilityHidden(true)
    }
}

private struct ProDetails: View {
    /// What it does, and whether it is free. Only things this version really has are listed.
    private struct Row {
        let text: String
        let isFree: Bool
        init(_ text: String, _ isFree: Bool) { self.text = text; self.isFree = isFree }
    }

    private struct Question {
        let text: String
        let answer: String
        init(_ text: String, _ answer: String) { self.text = text; self.answer = answer }
    }

    private static let rows = [
        Row("Scroll your roll like a feed", true), Row("Swipe left to Trash, right to undo", true), Row("Favorites", true),
        Row("Share to any app", true), Row("Unlimited swipes", true), Row("Camera", true), Row("Home screen widgets", true), Row("Private tags", false), Row("Move into albums in one motion", false),
        Row("Cleanup picks: screenshots, copies, blurry", false), Row("Memories", false), Row("Search and timeline", false), Row("Photo and video editor", false),
        Row("Locked album", false),
    ]

    private static let questions = [
        Question("Is it really one payment?", "Yes. Pay once, keep Pro forever. No subscription, nothing renews."),
        Question("New phone?", "Sign in with the same Apple Account and tap Restore."),
        Question("Do my photos leave my phone?", "MyRoll never uploads them. No MyRoll account, no cloud, no ads."),
        Question("Can I get a refund?", "Refunds go through Apple, under its refund policy."),
        Question("What stays free?", "Scrolling your roll, favorites, swipe left to Trash, swipe right to undo, Trash, sharing and the camera. Unlimited."),
    ]

    @Environment(ProStore.self) private var pro
    @State private var openQuestion: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Free vs Pro").padding(.top, 60)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Spacer()
                    Text("FREE").foregroundStyle(Palette.muted).frame(width: 48)
                    Text("PRO").foregroundStyle(Palette.lime).frame(width: 48)
                }
                .scaledFont(11, weight: .black)
                .padding(.vertical, 10)
                .accessibilityHidden(true)
                ForEach(Self.rows, id: \.text) { row in
                    HStack(spacing: 0) {
                        Text(row.text).scaledFont(13.5, weight: .semibold).frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: row.isFree ? "checkmark" : "minus")
                            .foregroundStyle(row.isFree ? Palette.softWhite : Palette.panelRaised)
                            .frame(width: 48)
                        Image(systemName: "checkmark").foregroundStyle(Palette.lime).frame(width: 48)
                    }
                    .font(.system(size: 13, weight: .bold))
                    .padding(.vertical, 9)
                    .accessibilityElement()
                    .accessibilityLabel("\(row.text): \(row.isFree ? "free" : "Pro")")
                }
            }
            .padding(.leading, 14)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 18))

            title("Questions").padding(.top, 18)
            ForEach(Self.questions, id: \.text) { question in
                let isOpen = openQuestion == question.text
                Button { withAnimation(.easeOut(duration: 0.15)) { openQuestion = isOpen ? nil : question.text } } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(question.text).scaledFont(14.5, weight: .bold)
                            Spacer()
                            Image(systemName: isOpen ? "minus" : "plus").scaledFont(13, weight: .bold).foregroundStyle(Palette.muted)
                        }
                        if isOpen { Text(question.answer).scaledFont(13.5).foregroundStyle(Palette.muted) }
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
            QuietLink(title: "Restore purchase") { Task { await pro.restore() } }.frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 18)
    }

    private func title(_ text: String) -> some View {
        Text(text).scaledFont(20, weight: .black).accessibilityAddTraits(.isHeader)
    }
}

// MARK: - You're Pro

private struct ProUnlockedView: View {
    @Environment(ProStore.self) private var pro
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Palette.ink.ignoresSafeArea()
            if !reduceMotion { Confetti().ignoresSafeArea().accessibilityHidden(true) }
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "checkmark")
                    .font(.system(size: 62, weight: .bold))
                    .foregroundStyle(Palette.onLime)
                    .frame(width: 150, height: 150)
                    .background(Palette.lime, in: Circle())
                    .padding(.bottom, 22)
                    .accessibilityHidden(true)
                Text("You’re Pro.").scaledFont(38, weight: .black).accessibilityAddTraits(.isHeader)
                Text("Everything’s unlocked. Forever.").scaledFont(15).foregroundStyle(Palette.muted)
                Spacer()
                Button { pro.close() } label: {
                    Text("Let’s roll")
                        .scaledFont(17, weight: .black)
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(Palette.softWhite, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

private struct Confetti: View {
    private static let colors = [Palette.lime, Palette.softWhite, Palette.statsVideo, Palette.lime, Palette.heart]
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSince(start) / 3.2
            Canvas { context, size in
                for piece in 0..<28 {
                    let speed = 1 + Double(piece % 4) * 0.18
                    let part = (time * speed + Double(piece % 9) / 9).truncatingRemainder(dividingBy: 1)
                    var copy = context
                    copy.translateBy(x: size.width * CGFloat((piece * 37) % 100) / 100, y: (size.height + 40) * CGFloat(part) - 20)
                    copy.rotate(by: .degrees(part * 540))
                    copy.fill(Path(roundedRect: CGRect(x: -4.5, y: -7, width: 9, height: 14), cornerRadius: 2), with: .color(Self.colors[piece % 5]))
                }
            }
        }
    }
}

// MARK: - Pieces

private struct ProTag: View {
    var body: some View {
        Text("PRO")
            .scaledFont(10.5, weight: .black)
            .kerning(1.6)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Palette.softWhite, in: RoundedRectangle(cornerRadius: 7))
    }
}

private struct ProHeadline: View {
    let text: String

    var body: some View {
        Text(text)
            .scaledFont(44, weight: .black)
            .kerning(-2)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The feature's icon, popping in the way the heart does in the feed.
private struct PopIcon: View {
    let name: String
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .medium))
            .rotationEffect(.degrees(-12))
            .scaleEffect(isShown ? 1 : 0)
            .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.45)) { isShown = true } }
            .accessibilityHidden(true)
    }
}

/// Pops in over the first photo of the story, then floats away.
private struct PassingIcon: View {
    let name: String
    @State private var isGone = false

    var body: some View {
        PopIcon(name: name, size: 110)
            .scaleEffect(isGone ? 0.5 : 1)
            .opacity(isGone ? 0 : 1)
            .offset(y: isGone ? -60 : 0)
            // Half a second for the pop itself, then a moment to see it.
            .onAppear { withAnimation(Motion.standard(0.38).delay(1.15)) { isGone = true } }
            .allowsHitTesting(false)
    }
}

/// The price, the button, and what the App Store says.
private struct BuyArea: View {
    let title: String
    let note: String
    @Environment(ProStore.self) private var pro

    var body: some View {
        VStack(spacing: 0) {
            if let price = pro.price {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(price).scaledFont(34, weight: .black).kerning(-1.2)
                    Text("once").scaledFont(14, weight: .bold)
                    Spacer()
                    Text(note).scaledFont(13, weight: .semibold).foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.bottom, 14)
                .accessibilityElement(children: .combine)
            }
            Button { Task { await pro.buy() } } label: {
                Text(pro.isBusy ? "One moment…" : title)
                    .scaledFont(18, weight: .black)
                    .foregroundStyle(pro.isBusy ? Palette.muted : Palette.onLime)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(pro.isBusy ? Palette.panel : Palette.lime, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(pro.isBusy)
            .accessibilityIdentifier("pro-buy")
            if let message = pro.message {
                Text(message).scaledFont(13).foregroundStyle(Palette.muted).multilineTextAlignment(.center).padding(.top, 8)
            }
        }
    }
}

private struct QuietLink: View {
    let title: String
    var icon: String? = nil
    var isStrong = false
    /// The icon moves up and down.
    var bobs = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                if let icon {
                    if bobs {
                        Loop { time in
                            Image(systemName: icon).offset(y: 4 * CGFloat(Motion.swing(time, every: 0.7)))
                        }
                    } else {
                        Image(systemName: icon)
                    }
                }
            }
            .scaledFont(14, weight: isStrong ? .bold : .semibold)
            .foregroundStyle(isStrong ? Palette.softWhite : Palette.muted)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The one place on Home that sells Pro.
struct GetProCard: View {
    @Environment(ProStore.self) private var pro

    var body: some View {
        if !pro.isPro {
            Button { pro.open(.page) } label: {
                HStack(spacing: 12) {
                    Text("PRO")
                        .scaledFont(10.5, weight: .black)
                        .foregroundStyle(Palette.lime)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Unlock all of MyRoll").scaledFont(14, weight: .heavy)
                        Text("Pay once. No subscription.").scaledFont(12).foregroundStyle(Palette.muted)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Text("Get Pro")
                        .scaledFont(14, weight: .heavy)
                        .foregroundStyle(Palette.ink)
                        .fixedSize()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(Palette.softWhite, in: Capsule())
                }
                .foregroundStyle(Palette.softWhite)
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.vertical, 10)
                .background(Palette.panel, in: RoundedRectangle(cornerRadius: 20))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("get-pro")
        }
    }
}
