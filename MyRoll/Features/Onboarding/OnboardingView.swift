import SwiftUI
import UIKit

/// Android `MyRollReveal`: logo scales in on a radial gradient; on first launch the wordmark slides out.
struct SplashView: View {
    let isFirstLaunch: Bool
    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var logoScale: CGFloat = 0.9
    @State private var showWordmark = false

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(hex: 0x344321), Palette.ink], center: .center, startRadius: 10, endRadius: 420)
                .ignoresSafeArea()
            HStack(spacing: 12) {
                Image("MyRollLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 74, height: 74)
                    .scaleEffect(logoScale)
                if showWordmark {
                    Text("MyRoll")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
        }
        .task {
            let first = isFirstLaunch && !reduceMotion
            withAnimation(.easeOut(duration: first ? 0.38 : 0.22)) { logoScale = 1 }
            if first {
                try? await Task.sleep(nanoseconds: 220_000_000)
                withAnimation(.easeOut(duration: 0.3)) { showWordmark = true }
                try? await Task.sleep(nanoseconds: 650_000_000)
            } else {
                try? await Task.sleep(nanoseconds: 320_000_000)
            }
            onFinished()
        }
    }
}

/// Android `LaunchPanel` permission screen.
struct PermissionLandingView: View {
    @Environment(PhotoLibrary.self) private var library

    private var denied: Bool { library.access == .denied }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image("MyRollLogo").resizable().scaledToFit().frame(width: 60, height: 60)
            Text(denied ? "Photo access is off" : "Your gallery, ready to scroll")
                .font(.system(size: 28, weight: .bold))
                .multilineTextAlignment(.center)
                .padding(.top, 22)
            Text(denied
                 ? "Turn on access in Settings › MyRoll › Photos to see your photos and videos in MyRoll."
                 : "Allow access to see your photos and videos in MyRoll.")
                .font(.system(size: 15))
                .foregroundStyle(Color(hex: 0xB8BCB1))
                .multilineTextAlignment(.center)
                .padding(.top, 10)
            Button(denied ? "Open Settings" : "Allow") {
                if denied {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } else {
                    Task { await library.requestAccess() }
                }
            }
            .buttonStyle(LimeButtonStyle(cornerRadius: 16))
            .accessibilityIdentifier("allow-photo-access")
            .padding(.top, 28)
            Text("You can choose which photos to share with MyRoll.")
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .padding(.top, 12)
            Spacer()
        }
        .padding(.horizontal, 28)
    }
}

/// Android `SortOnboarding`: an 8-step interactive demo on sample photos.
struct DemoGuideView: View {
    let onFinished: () -> Void

    fileprivate struct Sample: Identifiable, Equatable {
        let id: String
        let title: String
        var favorite: Bool
    }

    private static let steps: [(tab: String, text: String)] = [
        ("Sort", "Swipe up for the next photo. Swipe down to go back."),
        ("Sort", "Swipe left. Let go when you see Release to trash."),
        ("Sort", "Tap the heart to keep a favorite close."),
        ("Sort", "Tap Move for all albums. Hold, slide, and release for a quick move."),
        ("Sort", "Tap Tag and add a word you’ll remember."),
        ("Search", "Search for Birthday day to find the photo you just tagged."),
        ("Home", "See a Daily Memory, recent photos, and your gallery activity."),
        ("You", "Find Favorites, restore photos from Trash, or open Settings."),
    ]

    @State private var step = 0
    @State private var userInteracted = false
    @State private var samples: [Sample] = [
        Sample(id: "guide_travel", title: "Mountain lake", favorite: false),
        Sample(id: "guide_pet", title: "Favorite pup", favorite: true),
        Sample(id: "guide_birthday", title: "Birthday", favorite: false),
        Sample(id: "guide_forest", title: "Forest", favorite: false),
    ]
    @State private var index = 0
    @State private var dragOffset: CGSize = .zero
    @State private var hint: String?
    @State private var searchText = ""

    private var tabName: String { Self.steps[step].tab }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack {
                switch tabName {
                case "Search": demoSearch
                case "Home": demoHome
                case "You": demoYou
                default: demoStage
                }
                if let hint {
                    VStack {
                        Spacer()
                        Text(hint)
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 10))
                            .padding(.bottom, 14)
                    }
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            bottomPanel
        }
        .background(Palette.ink.ignoresSafeArea())
        .task(id: step) { await autoPlay() }
        .task(id: hint) {
            guard hint != nil else { return }
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation { hint = nil }
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 10) {
            Text("DEMO")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Palette.lime, in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text("MyRoll quick guide").font(.system(size: 14, weight: .semibold))
                Text("Sample photos · \(tabName) \(step + 1) of \(Self.steps.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            Button("Skip demo", action: onFinished)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Palette.panelRaised)
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Self.steps[step].text)
                .font(.system(size: 14))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button("Back") { go(to: step - 1) }
                    .foregroundStyle(Palette.muted)
                    .disabled(step == 0)
                Spacer()
                Button(step == Self.steps.count - 1 ? "Finish demo" : "Next step") {
                    if step == Self.steps.count - 1 { onFinished() } else { go(to: step + 1) }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(Palette.lime, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(16)
        .background(Palette.panel)
    }

    private func go(to newStep: Int) {
        guard newStep >= 0, newStep < Self.steps.count else { return }
        withAnimation(.easeInOut(duration: 0.25)) { step = newStep }
    }

    private func show(_ text: String) {
        Haptics.tick()
        withAnimation { hint = text }
    }

    /// Steps 1–4 advance by themselves every 3.15 s until the user interacts (as on Android).
    private func autoPlay() async {
        if step == 2 {
            try? await Task.sleep(nanoseconds: 560_000_000)
            if !userInteracted { toggleFavorite(auto: true) }
        }
        if step == 5 {
            searchText = ""
            try? await Task.sleep(nanoseconds: 400_000_000)
            for character in "Birthday day" {
                guard !Task.isCancelled else { return }
                searchText.append(character)
                try? await Task.sleep(nanoseconds: 55_000_000)
            }
        }
        guard step < 4, !userInteracted else { return }
        try? await Task.sleep(nanoseconds: 3_150_000_000)
        if !Task.isCancelled, !userInteracted { go(to: step + 1) }
    }

    // MARK: Demo screens

    private var current: Sample? { samples.indices.contains(index) ? samples[index] : samples.first }

    private var demoStage: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                Palette.stage
                if let current {
                    guideImage(current.id)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .offset(x: min(dragOffset.width, 0), y: dragOffset.height * 0.6)
                        .id(current.id)
                        .transition(.opacity)
                    if dragOffset.width < -40 {
                        ReleaseToTrashPill(progress: min(1, -dragOffset.width / (geo.size.width * 0.36)))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            .padding(.leading, 18)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current.title).font(.system(size: 14, weight: .medium))
                        Text("Sample photo").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(hex: 0x10130F, opacity: 0.6), in: RoundedRectangle(cornerRadius: 14))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(12)

                    VStack(spacing: 9) {
                        RailButton(icon: current.favorite ? "heart.fill" : "heart", title: "Favorite",
                                   tint: current.favorite ? Palette.heart : Palette.softWhite) { toggleFavorite(auto: false) }
                        RailButton(icon: "tag", title: "Tag") { interact(); show("Tagged Birthday") }
                        RailButton(icon: "paperplane.fill", title: "Move", tint: Palette.lime, size: 50, background: Palette.moveButton) {
                            interact(); show("Moved to Birthday")
                        }
                        RailButton(icon: "square.and.arrow.up", title: "Share") { interact(); show("Share a photo") }
                    }
                    .padding(.trailing, 10)
                    .padding(.bottom, 70)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 15)
                    .onChanged { dragOffset = $0.translation }
                    .onEnded { value in
                        interact()
                        let dx = value.translation.width, dy = value.translation.height
                        if dx < -geo.size.width * 0.36, abs(dx) > abs(dy) * 1.25 {
                            trashCurrent()
                        } else if abs(dy) > abs(dx) * 1.25, abs(dy) > 26 {
                            withAnimation(.easeOut(duration: 0.3)) {
                                index = dy < 0 ? min(index + 1, samples.count - 1) : max(index - 1, 0)
                            }
                        }
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragOffset = .zero }
                    }
            )
        }
    }

    private var demoSearch: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted)
                Text(searchText.isEmpty ? "Search your gallery" : searchText)
                    .foregroundStyle(searchText.isEmpty ? Palette.muted : Palette.softWhite)
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 15))
            if searchText.count >= 8 {
                Text("1 match").font(.system(size: 12)).foregroundStyle(Palette.muted)
                guideImage("guide_birthday")
                    .frame(width: 120, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .bottomLeading) {
                        Text("Birthday day")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(5)
                            .background(Palette.lime, in: Capsule())
                            .foregroundStyle(Palette.ink)
                            .padding(6)
                    }
            }
            Spacer()
        }
        .padding(18)
    }

    private var demoHome: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack(alignment: .bottomLeading) {
                guideImage("guide_travel").frame(height: 176).clipped()
                LinearGradient(colors: [.clear, Color(hex: 0x11130F, opacity: 0.87)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 4) {
                    Text("✦ DAILY MEMORY").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.lime)
                    Text("Mountain lake").font(.system(size: 15, weight: .semibold))
                    Text("1 year ago today").font(.system(size: 11)).foregroundStyle(Palette.muted)
                }
                .padding(14)
            }
            .frame(height: 176)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array([0.3, 0.6, 0.18, 1.0, 0.45, 0.08, 0.7].enumerated()), id: \.offset) { _, value in
                    RoundedRectangle(cornerRadius: 8)
                        .fill(value > 0.1 ? Palette.lime : Palette.panelRaised)
                        .frame(height: 88 * value)
                }
            }
            .frame(height: 88)
            .card()
            Spacer()
        }
        .padding(18)
    }

    private var demoYou: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("Favorites").padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Palette.panelRaised, in: Capsule()).foregroundStyle(Palette.lime)
                Text("Trash").padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Palette.panel, in: Capsule()).foregroundStyle(Palette.muted)
            }
            .font(.system(size: 13, weight: .semibold))
            HStack(spacing: 4) {
                ForEach(samples.filter(\.favorite)) { sample in
                    guideImage(sample.id).frame(width: 110, height: 110).clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            Spacer()
        }
        .padding(18)
    }

    // MARK: Actions

    private func interact() { userInteracted = true }

    private func toggleFavorite(auto: Bool) {
        if !auto { interact() }
        guard samples.indices.contains(index) else { return }
        samples[index].favorite.toggle()
        show(samples[index].favorite ? "Added to Favorites" : "Removed from Favorites")
    }

    private func trashCurrent() {
        guard samples.count > 1, samples.indices.contains(index) else { return }
        withAnimation { _ = samples.remove(at: index); index = min(index, samples.count - 1) }
        show("Moved to Trash")
    }

    private func guideImage(_ name: String) -> some View {
        Group {
            if let path = Bundle.main.path(forResource: name, ofType: "webp"), let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Palette.panelRaised
            }
        }
    }
}
