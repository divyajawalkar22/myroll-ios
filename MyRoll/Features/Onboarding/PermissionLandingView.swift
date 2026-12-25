import SwiftUI
import UIKit

/// Asks for photo access. Android equivalent: `GalleryAccessScreen`.
/// Apple's rule for a screen before its own prompt: one button, not called "Allow", and no way around it.
/// "Not now" therefore appears only after iOS has given an answer.
struct PermissionLandingView: View {
    let onNotNow: () -> Void

    @Environment(PhotoLibrary.self) private var library

    private var title: Text {
        switch library.access {
        case .denied: return Text("Photo access is off")
        case .restricted: return Text("Photo access is blocked")
        case .notDetermined, .limited, .full:
            return Text("Let’s meet your \(Text("gallery.").foregroundStyle(Palette.lime))")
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
                    AccessCollage(width: min(geo.size.width - 54, geo.size.height < 640 ? 251 : 330))
                    VStack(spacing: 12) {
                        title
                            .scaledFont(geo.size.height < 640 ? 28 : 37, weight: .bold)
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
            LinearGradient(colors: [Palette.offerGlow, Palette.ink, Palette.ink], startPoint: .top, endPoint: .bottom)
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

/// Nine tilted sample photos with two small badges. Decorative, so VoiceOver skips it.
private struct AccessCollage: View {
    private struct Tile {
        let photo: SampleImage
        let tilt: Double
    }

    private static let tiles = [
        Tile(photo: .lakeSit, tilt: -4), Tile(photo: .candles, tilt: 3), Tile(photo: .retriever, tilt: -3),
        Tile(photo: .forest, tilt: 0), Tile(photo: .livingRoom, tilt: 0), Tile(photo: .paintedHands, tilt: -4),
        Tile(photo: .koi, tilt: 4), Tile(photo: .lakeTrail, tilt: -3), Tile(photo: .birthdayGirl, tilt: 4),
    ]

    let width: CGFloat

    var body: some View {
        VStack(spacing: 9) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 9) {
                    ForEach(0..<3, id: \.self) { column in tile(row * 3 + column) }
                }
            }
        }
        .frame(width: width)
        .overlay(alignment: .topTrailing) {
            badge("your roll", text: Palette.ink, fill: Palette.softWhite)
                .rotationEffect(.degrees(6))
                .offset(x: 4, y: -12)
        }
        .overlay(alignment: .bottomLeading) {
            badge("stays on your iPhone", text: Palette.lime, fill: Palette.limeBadge, line: Palette.lime)
                .rotationEffect(.degrees(-5))
                .offset(x: -5, y: 12)
        }
        .accessibilityHidden(true)
    }

    private func tile(_ index: Int) -> some View {
        let side = (width - 18) / 3
        let shape = RoundedRectangle(cornerRadius: 19)
        return SamplePhoto(photo: Self.tiles[index].photo, width: 360)
            .frame(width: side, height: side)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Palette.softWhite, lineWidth: index == 4 ? 3 : 0) }
            .rotationEffect(.degrees(Self.tiles[index].tilt))
    }

    private func badge(_ title: String, text: Color, fill: Color, line: Color = .clear) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(text)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(fill, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(line) }
    }
}
