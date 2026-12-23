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
