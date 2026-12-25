import SwiftUI

/// The person's own library in numbers, counted on the iPhone, over a wall of sample photos.
/// Android equivalent: `RollScreen`.
struct RollStep: View {
    let onNext: () -> Void

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.staysStill) private var staysStill
    @State private var isLoading = true
    /// Nil when the library couldn't be read in time.
    @State private var summary: RollSummary?
    @State private var clock = 0.0

    var body: some View {
        RollStage(clock: clock, isLoading: isLoading, summary: summary, isLimited: library.access == .limited, onNext: onNext)
            .task {
                guard isLoading else { return }
                summary = await count()
                guard !Task.isCancelled else { return }
                isLoading = false
                if staysStill {
                    clock = RollStage.end
                } else {
                    // The wall appears first, then everything starts to move.
                    try? await Task.sleep(nanoseconds: 30_000_000)
                    withAnimation(.linear(duration: RollStage.end / 1000)) { clock = RollStage.end }
                }
            }
    }

    private func count() async -> RollSummary? {
        // Usually ready at once: MyRoll starts reading the library as soon as access is given.
        for _ in 0..<200 where !library.hasLoaded && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard library.hasLoaded else { return nil }
        let items = library.items
        let albums = library.canUseAlbums ? library.userAlbums.count : nil
        return await PhotoReader.read {
            RollSummary(entries: items.map {
                RollSummary.Entry(isVideo: $0.isVideo, isScreenshot: $0.asset.mediaSubtypes.contains(.photoScreenshot), date: $0.date)
            }, albums: albums)
        }
    }
}

private struct RollStage: View, Animatable {
    /// When the button arrives, in milliseconds.
    static let end = 3300.0

    /// Milliseconds since the count was ready.
    var clock: Double
    let isLoading: Bool
    let summary: RollSummary?
    let isLimited: Bool
    let onNext: () -> Void

    @Environment(\.onboardingFrame) private var frame

    var animatableData: Double {
        get { clock }
        set { clock = newValue }
    }

    var body: some View {
        ZStack {
            Palette.ink
            if !isLoading {
                let settled = Motion.settleCurve.value(at: Motion.clamp(clock / 2200))
                // Sample photos, so the person's own photos are never shown here.
                DriftingWall(corner: 12, slowdown: 1.35)
                    .frame(width: frame.width, height: frame.height)
                    .scaleEffect(1.5 - 0.5 * settled)
                    .rotationEffect(.degrees(-12 * (1 - settled)))
                    .opacity(Motion.clamp(clock / 550))
                    .transition(.identity)
            }
            LinearGradient(stops: [
                .init(color: Palette.ink.opacity(0.5), location: 0), .init(color: Palette.ink.opacity(0.15), location: 0.3),
                .init(color: Palette.ink.opacity(0.75), location: 0.55), .init(color: Palette.ink.opacity(0.97), location: 0.78),
                .init(color: Palette.ink.opacity(0.97), location: 1),
            ], startPoint: .top, endPoint: .bottom)
                .opacity(Motion.clamp((clock - 1400) / 1000))
                .allowsHitTesting(false)

            OnboardingProgress(step: .roll).frame(maxHeight: .infinity, alignment: .top)

            if isLoading {
                ProgressView().controlSize(.large).tint(Palette.lime).accessibilityLabel("Counting your photos")
            } else {
                VStack(alignment: .leading, spacing: 0) { result }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.horizontal, 24)
                    .padding(.bottom, frame.bottom + 116)
            }

            if clock >= Self.end {
                VoltButton(title: "Let’s go", action: onNext)
                    .accessibilityIdentifier("roll-continue")
                    .rise(seconds: 0.5)
                    .padding(.horizontal, 22)
                    .padding(.bottom, frame.bottom + 32)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.identity)
            }
        }
        .foregroundStyle(Palette.softWhite)
    }

    @ViewBuilder
    private var result: some View {
        if let summary, !summary.isEmpty {
            if let year = summary.oldestYear {
                Text("Since \(String(year))").scaledFont(15, weight: .bold).foregroundStyle(Palette.lime).modifier(arrival(1600))
            }
            Text(counted(summary.photos))
                .scaledFont(64, weight: .black)
                .kerning(-3)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.top, 6)
                .modifier(arrival(1700))
            Text("photos in your roll").scaledFont(20, weight: .heavy).kerning(-0.5).modifier(arrival(1750))
            HStack(spacing: 10) {
                box(summary.videos, "videos").modifier(arrival(1900))
                box(summary.screenshots, "screenshots").modifier(arrival(2000))
                if let albums = summary.albums { box(albums, "albums").modifier(arrival(2100)) }
            }
            .padding(.top, 22)
            if isLimited {
                note("Counting only the photos you picked. You can add more anytime.", size: 14).padding(.top, 12).modifier(arrival(2200))
            }
        } else if summary != nil {
            title("Your roll is empty, for now.", size: 32).modifier(arrival(1600))
            note("New photos and videos show up here as soon as you take them.", size: 16).padding(.top, 8).modifier(arrival(1700))
        } else {
            title("Your roll is ready.", size: 34).modifier(arrival(1600))
            note("MyRoll couldn’t count your photos just now. They’ll show up in the app.", size: 16).padding(.top, 8).modifier(arrival(1700))
        }
    }

    private func title(_ text: String, size: CGFloat) -> some View {
        Text(text).scaledFont(size, weight: .black).accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String, size: CGFloat) -> some View {
        Text(text).scaledFont(size).foregroundStyle(Palette.muted)
    }

    private func box(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(counted(value)).scaledFont(20, weight: .black)
            Text(label).scaledFont(12).foregroundStyle(Palette.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.panel.opacity(0.85), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    /// Counts up to the number.
    private func counted(_ value: Int) -> String {
        let part = 1 - pow(1 - Motion.clamp((clock - 1700) / 1600), 3)
        return Int((Double(value) * part).rounded()).formatted()
    }

    /// Fades and lifts something in once the clock passes `start`.
    private func arrival(_ start: Double) -> RollArrival {
        RollArrival(part: 1 - pow(1 - Motion.clamp((clock - start) / 500), 3))
    }
}

private struct RollArrival: ViewModifier {
    let part: Double

    func body(content: Content) -> some View {
        content.opacity(part).offset(y: (1 - CGFloat(part)) * 16)
    }
}
