import SwiftUI
import UIKit

/// MyRoll colors, matching the Android app's Theme.kt.
enum Palette {
    static let ink = Color(hex: 0x11130F)
    static let panel = Color(hex: 0x1A1D18)
    static let panelRaised = Color(hex: 0x252920)
    static let lime = Color(hex: 0xC8F36A)
    static let limeDeep = Color(hex: 0x202719)
    static let softWhite = Color(hex: 0xF3F3EC)
    static let muted = Color(hex: 0xB0B4A8)
    static let danger = Color(hex: 0xFF6B6B)
    /// Viewer background (Android `#080908`).
    static let stage = Color(hex: 0x080908)
    static let trashRed = Color(hex: 0xFF476F)
    static let heart = Color(hex: 0xFF718B)
    static let videoBlue = Color(hex: 0x5A78FF)
    static let moveButton = Color(hex: 0x2F362C, opacity: 0.91)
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
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Palette.limeDeep)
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
            .font(.system(size: 10, weight: .bold))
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
