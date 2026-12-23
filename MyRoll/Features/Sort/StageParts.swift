import SwiftUI

/// What VoiceOver says and offers for the photo or video on screen, because it can't use the sorter's swipes.
struct StageAccessibility: ViewModifier {
    let label: String
    /// "3 of 12".
    let value: String
    /// Next (1) or previous (-1).
    let step: (Int) -> Void
    let trash: (() -> Void)?
    let undo: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(value)
            .accessibilityIdentifier("sort-media")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(1)
                case .decrement: step(-1)
                @unknown default: break
                }
            }
            .accessibilityActions {
                if let trash { Button("Move to Trash", action: trash) }
                if let undo { Button("Undo", action: undo) }
            }
    }
}

/// Drops in and turns while the first item is pulled down. Lit up once letting go will refresh.
struct RefreshMark: View {
    let progress: CGFloat

    var body: some View {
        Image(systemName: "arrow.clockwise")
            .scaledFont(18, weight: .semibold)
            .foregroundStyle(progress >= 1 ? Palette.ink : Palette.softWhite)
            .frame(width: 40, height: 40)
            .background(progress >= 1 ? Palette.softWhite : Palette.panel.opacity(0.9), in: Circle())
            .rotationEffect(.degrees(300 * progress))
            .scaleEffect(0.6 + 0.4 * progress)
            .opacity(progress)
            .accessibilityHidden(true)
    }
}

/// A word in the middle of the screen that says what just happened, then leaves. Android equivalent: `ActionStamp`.
struct Stamp: Equatable {
    let text: String
    let time = Date()
}

struct ActionStamp: View {
    let stamp: Stamp?
    @State private var shown: Stamp?

    var body: some View {
        ZStack {
            if let shown {
                Text(shown.text)
                    .scaledFont(17, weight: .semibold)
                    .foregroundStyle(Palette.softWhite)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Palette.ink.opacity(0.58), in: RoundedRectangle(cornerRadius: 14))
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .task(id: stamp) {
            // An old stamp isn't repeated when the sorter comes back on screen.
            guard let stamp, Date().timeIntervalSince(stamp.time) < 1 else { return }
            withAnimation(.easeOut(duration: 0.15)) { shown = stamp }
            AccessibilityNotification.Announcement(stamp.text).post()
            try? await Task.sleep(nanoseconds: 850_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) { shown = nil }
        }
    }
}

/// The big heart that pops up and floats away when an item becomes a favorite.
struct HeartBurst: View {
    /// Goes up by one for every new favorite.
    let count: Int

    private struct Look {
        var scale = 0.01
        var rise = 0.0
        var opacity = 0.0
    }

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 104))
            .foregroundStyle(Palette.heart)
            .rotationEffect(.degrees(-12))
            .keyframeAnimator(initialValue: Look(), trigger: count) { heart, look in
                heart.scaleEffect(look.scale).offset(y: look.rise).opacity(look.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    CubicKeyframe(1.22, duration: 0.16)
                    CubicKeyframe(0.9, duration: 0.1)
                    CubicKeyframe(1.05, duration: 0.09)
                    CubicKeyframe(1, duration: 0.07)
                    LinearKeyframe(1, duration: 0.23)
                    CubicKeyframe(0.45, duration: 0.45)
                }
                KeyframeTrack(\.rise) {
                    LinearKeyframe(0, duration: 0.65)
                    CubicKeyframe(-80, duration: 0.45)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(1, duration: 0.12)
                    LinearKeyframe(1, duration: 0.53)
                    LinearKeyframe(0, duration: 0.45)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
