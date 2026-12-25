import SwiftUI
import UIKit

/// Asks for photo access over a blurred wall of photos. Android equivalent: `AccessScreen`.
/// Apple's rule for a screen before its own prompt: one button, not called "Allow", and no way around it.
/// "Not now" therefore appears only after iOS has given an answer.
struct AccessStep: View {
    private struct Peek {
        let photo: SampleImage
        let x: CGFloat
        let angle: Double
        let delay: Double
        let blur: CGFloat
    }

    private static let peeks = [
        Peek(photo: .sea, x: -92, angle: -10, delay: 0, blur: 3.5),
        Peek(photo: .retriever, x: 92, angle: 10, delay: 0.4, blur: 3.5),
        Peek(photo: .birthdayGirl, x: 0, angle: 0, delay: 0.2, blur: 2.3),
    ]

    let onGranted: () -> Void
    let onNotNow: () -> Void

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.onboardingFrame) private var frame
    @State private var isAsking = false

    /// iOS asks only once. After a no, only Settings can change it.
    private var wasRefused: Bool { library.access == .denied || library.access == .restricted }

    private var note: String {
        switch library.access {
        case .denied: return "Turn on Photos in Settings."
        case .restricted: return "Photos are blocked on this iPhone."
        case .notDetermined, .limited, .full: return "Photos never leave your iPhone."
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Palette.ink
            Loop { time in
                AccessWall()
                    .frame(width: frame.width + 40, height: frame.height + 40)
                    .scaleEffect(1.08 + 0.08 * Motion.swing(time, every: 3.5))
            }
            .frame(width: frame.width, height: frame.height)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            OnboardingProgress(step: .access)

            peeks
                .opacity(wasRefused ? 0.45 : 1)
                .animation(Motion.standard(0.4), value: wasRefused)
                .padding(.top, frame.height * 234 / 844)

            VStack(spacing: 16) {
                Text(wasRefused ? "No photos, no feed." : "Your roll is waiting.")
                    .scaledFont(32, weight: .black)
                    .kerning(-1.3)
                    .minimumScaleFactor(0.6)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    Image(systemName: "lock").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.lime)
                    Text(note).scaledFont(14, weight: .semibold)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Palette.panel.opacity(0.7), in: RoundedRectangle(cornerRadius: 18))
                .accessibilityElement(children: .combine)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(Palette.softWhite)
            .padding(.horizontal, 24)
            .rise(seconds: 0.6)
            .padding(.top, frame.height * 470 / 844)

            buttons
                .padding(.horizontal, 22)
                .padding(.bottom, frame.bottom + (wasRefused ? 24 : 32))
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        // Also when access was turned on in Settings meanwhile.
        .onChange(of: library.canRead, initial: true) {
            if library.canRead { onGranted() }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if wasRefused {
            VStack(spacing: 12) {
                if library.access == .denied {
                    VoltButton(title: "Open Settings") { UIApplication.shared.openAppSettings() }
                }
                Button(action: onNotNow) {
                    Text("Not now")
                        .scaledFont(15, weight: .semibold)
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FlatButtonStyle())
                .accessibilityIdentifier("photo-access-not-now")
            }
        } else {
            VoltButton(title: "Continue") { ask() }
                .accessibilityIdentifier("allow-photo-access")
        }
    }

    private func ask() {
        guard !isAsking else { return }
        isAsking = true
        Task {
            await library.requestAccess()
            isAsking = false
        }
    }

    /// Three photos peeking out, still blurred until access is given.
    private var peeks: some View {
        ZStack(alignment: .top) {
            ForEach(Self.peeks.indices, id: \.self) { index in
                let peek = Self.peeks[index]
                Loop { time in
                    SamplePhoto(photo: peek.photo, width: 320)
                        .blur(radius: peek.blur)
                        .overlay { Color.black.opacity(0.2) }
                        .frame(width: 128, height: 168)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                        .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
                        .rotationEffect(.degrees(peek.angle))
                        .offset(x: peek.x, y: -10 * CGFloat(Motion.swing(time, every: 1.6, delay: peek.delay)))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Fifteen blurred photos behind the question.
private struct AccessWall: View {
    private static let photos: [SampleImage] = [
        .koi, .leafKitten, .lakeTrail, .paintedHands, .sparklers, .woodsWalk, .peak, .catBench, .retriever,
    ]

    var body: some View {
        VStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { row in
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { column in
                        SamplePhoto(photo: Self.photos[(row * 3 + column) * 4 % Self.photos.count], width: 200)
                    }
                }
            }
        }
        // As strong as Android's 18.
        .blur(radius: 10.5)
        .overlay { Color.black.opacity(0.55) }
    }
}
