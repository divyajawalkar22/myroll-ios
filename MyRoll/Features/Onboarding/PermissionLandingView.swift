import SwiftUI
import UIKit

/// Asks for photo access. Android equivalent: `GalleryAccessScreen`.
/// Apple's rule for a screen before its own prompt: one button, not called "Allow", and no way around it.
/// "Not now" therefore appears only after iOS has given an answer.
struct PermissionLandingView: View {
    let onNotNow: () -> Void

    @Environment(PhotoLibrary.self) private var library

    private var title: String {
        switch library.access {
        case .denied: return "Photo access is off"
        case .restricted: return "Photo access is blocked"
        case .notDetermined, .limited, .full: return "Let’s meet your gallery."
        }
    }

    private var message: String {
        switch library.access {
        case .denied:
            return "MyRoll can’t show your photos and videos yet. In Settings, tap Photos, then choose what MyRoll can see."
        case .restricted:
            return "Screen Time or a work profile on this iPhone stops MyRoll from seeing photos. Whoever manages it can change that."
        case .notDetermined, .limited, .full:
            return "Swipe through your photos and videos to sort them. They stay on your iPhone."
        }
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 24) {
                    AccessCollage(width: min(geo.size.width - 90, geo.size.height < 600 ? 190 : 270))
                    VStack(spacing: 12) {
                        Text(title)
                            .scaledFont(32, weight: .bold)
                            .accessibilityAddTraits(.isHeader)
                        Text(message)
                            .scaledFont(15)
                            .foregroundStyle(Palette.mutedWarm)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 6) {
                Image("MyRollLogo").resizable().scaledToFit().frame(width: 34, height: 34)
                Text("MyRoll").scaledFont(24, weight: .bold)
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .accessibilityElement(children: .combine)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
        .background {
            LinearGradient(colors: [Palette.revealGlow, Palette.ink, Palette.ink], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }

    private var buttons: some View {
        VStack(spacing: 4) {
            if library.access == .notDetermined {
                Button("Continue") { Task { await library.requestAccess() } }
                    .buttonStyle(LimeButtonStyle(cornerRadius: 28))
                    .accessibilityIdentifier("allow-photo-access")
            } else {
                if library.access == .denied {
                    Button("Open Settings") { UIApplication.shared.openAppSettings() }
                        .buttonStyle(LimeButtonStyle(cornerRadius: 28))
                }
                Button("Not now", action: onNotNow)
                    .scaledFont(15, weight: .medium)
                    .foregroundStyle(Palette.softWhite)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("photo-access-not-now")
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }
}

/// Tilted sample photos with two small badges. Decorative, so VoiceOver skips it.
private struct AccessCollage: View {
    let width: CGFloat

    private static let photos = [("guide_travel", -4.0), ("guide_birthday", 3.0), ("guide_pet", -3.0), ("guide_forest", 4.0)]

    var body: some View {
        let side = (width - 9) / 2
        LazyVGrid(columns: [GridItem(.fixed(side), spacing: 9), GridItem(.fixed(side), spacing: 9)], spacing: 9) {
            ForEach(Self.photos, id: \.0) { name, tilt in
                GuideImage(name: name)
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: 19))
                    .rotationEffect(.degrees(tilt))
            }
        }
        .frame(width: width)
        .overlay(alignment: .topTrailing) {
            badge("your roll", text: Palette.ink, fill: Palette.softWhite)
                .rotationEffect(.degrees(6))
                .offset(x: 4, y: -12)
        }
        .overlay(alignment: .bottomLeading) {
            badge("stays on your iPhone", text: Palette.onLime, fill: Palette.lime)
                .rotationEffect(.degrees(-5))
                .offset(x: -5, y: 12)
        }
        .accessibilityHidden(true)
    }

    private func badge(_ title: String, text: Color, fill: Color) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(text)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(fill, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// A sample photo that ships with the app.
struct GuideImage: View {
    let name: String

    var body: some View {
        if let path = Bundle.main.path(forResource: name, ofType: "webp"), let image = UIImage(contentsOfFile: path) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Palette.panelRaised
        }
    }
}
