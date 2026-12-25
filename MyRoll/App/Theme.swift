import SwiftUI
import UIKit

/// MyRoll colors, matching Android `core/designsystem/Color.kt`.
enum Palette {
    // Surfaces
    static let ink = Color(hex: 0x0A0A0B)
    static let panel = Color(hex: 0x17171A)
    static let panelRaised = Color(hex: 0x2A2A2F)
    /// Viewer background.
    static let stage = Color(hex: 0x050506)
    /// Glow behind the logo on the launch screen.
    static let revealGlow = Color(hex: 0x3A4619)
    /// Shown while a sample photo loads.
    static let placeholder = Color(hex: 0x0E0E10)
    /// Glow at the top of the photo access screen.
    static let offerGlow = Color(hex: 0x232A0F)
    /// Fill of a badge with lime text.
    static let limeBadge = Color(hex: 0x1C2210)

    // Accent. Text on lime is always `onLime`.
    static let lime = Color(hex: 0xD4FF3F)
    static let onLime = ink

    // Text
    static let softWhite = Color(hex: 0xF5F5F2)
    static let muted = Color(hex: 0xA3A3AB)
    static let mutedWarm = Color(hex: 0xB4B4BB)

    // Status and media
    static let heart = Color(hex: 0xFF3B5C)
    static let error = Color(hex: 0xFF8B9B)
    static let danger = Color(hex: 0xFF6B6B)
    static let trashRed = Color(hex: 0xFF476F)
    static let videoBlue = Color(hex: 0x5A78FF)
    /// Videos and screenshots in the stats card and storage bar.
    static let statsVideo = Color(hex: 0x7FA0FF)
    static let statsScreenshot = Color(hex: 0x6B6B73)
    /// The dashed outline of "New album".
    static let dashedLine = Color(hex: 0x3A3A40)
    static let moveButton = panelRaised.opacity(0.91)
}

/// Text and icons that follow the text size chosen in iOS Settings.
private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight

    init(size: CGFloat, weight: Font.Weight) {
        let style: Font.TextStyle = switch size {
        case ..<13: .caption
        case ..<16: .subheadline
        case ..<18: .body
        case ..<24: .title3
        default: .title
        }
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight))
    }
}

extension View {
    /// A system font of `size` at the default text size, growing and shrinking with Dynamic Type.
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .regular) -> some View {
        modifier(ScaledFont(size: size, weight: weight))
    }
}

/// Light haptic tick, like Android's HapticFeedback.
@MainActor
enum Haptics {
    static func tick() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func press() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

struct LimeButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(15, weight: .semibold)
            .foregroundStyle(Palette.onLime)
            .padding(.horizontal, 22)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity)
            .background(Palette.lime.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: cornerRadius))
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .scaledFont(10, weight: .bold)
            .kerning(1.6)
            .foregroundStyle(Palette.muted)
    }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 22))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}
