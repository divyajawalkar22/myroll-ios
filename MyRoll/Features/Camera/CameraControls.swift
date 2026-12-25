import SwiftUI

// The camera's buttons and marks, with Android's sizes and colors. Android equivalent: `CameraControls.kt`.

enum CameraColors {
    static let background = Color(hex: 0x0E0E10)
    static let chip = Color(hex: 0x0A0A0B, opacity: 0.5)
    static let dial = Color(hex: 0x0A0A0B, opacity: 0.6)
    static let record = Color(hex: 0xE5484D)
    static let silver = Color(hex: 0xE6E6EA)
    static let steel = Color(hex: 0x8C8C93)
    /// The warm light around the viewfinder while recording a selfie video.
    static let videoLight = Color(hex: 0xFFF4E0)
}

/// The metal shutter with its film-advance lever. Red for video, and a red square while recording.
struct ShutterButton: View {
    let isVideo: Bool
    let isRecording: Bool
    let isEnabled: Bool
    let label: String
    /// The lever flicks when this changes.
    let shotCount: Int
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var leverAngle = -28.0

    var body: some View {
        ZStack {
            Button(action: action) { Color.clear.contentShape(Circle()) }
                .buttonStyle(MetalStyle(isVideo: isVideo, isRecording: isRecording))
                .frame(width: 96, height: 96)
                .opacity(isEnabled ? 1 : 0.5)
                .disabled(!isEnabled)
                .accessibilityLabel(label)
                .accessibilityIdentifier("camera-shutter")
            lever
        }
        .frame(width: 124, height: 104)
        .onChange(of: shotCount) {
            guard !reduceMotion else { return }
            Task {
                withAnimation(.easeOut(duration: 0.11)) { leverAngle = 16 }
                try? await Task.sleep(for: .milliseconds(110))
                withAnimation(.spring(response: 0.32, dampingFraction: 0.42)) { leverAngle = -28 }
            }
        }
    }

    private var lever: some View {
        Capsule()
            .fill(LinearGradient(colors: [CameraColors.silver, CameraColors.steel], startPoint: .top, endPoint: .bottom))
            .frame(width: 46, height: 16)
            .overlay(alignment: .trailing) { Circle().fill(Palette.ink).frame(width: 8, height: 8).padding(.trailing, 6) }
            .shadow(color: .black.opacity(0.45), radius: 0, y: 2)
            .rotationEffect(.degrees(leverAngle), anchor: UnitPoint(x: 4.0 / 46, y: 0.5))
            .offset(x: 46, y: -36)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct MetalStyle: ButtonStyle {
    let isVideo: Bool
    let isRecording: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                MetalButton(press: configuration.isPressed ? 1 : 0, video: isVideo ? 1 : 0, square: isRecording ? 1 : 0)
                    .animation(.spring(response: 0.16, dampingFraction: 0.6), value: configuration.isPressed)
                    .animation(.easeInOut(duration: 0.22), value: isVideo)
                    .animation(.spring(response: 0.32, dampingFraction: 0.7), value: isRecording)
            }
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed { Haptics.press() }
            }
    }
}

/// Draws the shutter. Each number runs from 0 to 1.
private struct MetalButton: View, Animatable {
    var press: Double
    var video: Double
    var square: Double

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(press, AnimatablePair(video, square)) }
        set {
            press = newValue.first
            video = newValue.second.first
            square = newValue.second.second
        }
    }

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            func circle(_ r: CGFloat, dy: CGFloat = 0) -> Path {
                Path(ellipseIn: CGRect(x: center.x - r, y: center.y + dy - r, width: r * 2, height: r * 2))
            }
            context.fill(circle(radius, dy: 5), with: .color(.black.opacity(0.55)))

            // The ridged silver edge.
            context.fill(circle(radius), with: .linearGradient(
                Gradient(colors: [CameraColors.silver, CameraColors.steel]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)
            ))
            var light = Path(), dark = Path()
            for index in 0..<144 {
                let angle = Double(index) * 2 * .pi / 144
                let dx = CGFloat(cos(angle)), dy = CGFloat(sin(angle))
                var line = Path()
                line.move(to: CGPoint(x: center.x + dx * (radius - 7), y: center.y + dy * (radius - 7)))
                line.addLine(to: CGPoint(x: center.x + dx * radius, y: center.y + dy * radius))
                if index % 2 == 0 { dark.addPath(line) } else { light.addPath(line) }
            }
            context.stroke(dark, with: .color(CameraColors.steel), lineWidth: 1.3)
            context.stroke(light, with: .color(CameraColors.silver), lineWidth: 1.3)

            // The dark ring.
            context.fill(circle(radius - 7), with: .linearGradient(
                Gradient(colors: [Palette.panelRaised, Palette.ink]), startPoint: .zero, endPoint: CGPoint(x: size.width * 0.6, y: size.height)
            ))

            // The dome sinks a little when pressed.
            let dome = (radius - 13) * CGFloat(1 - 0.07 * press)
            let side = dome * 2 + (dome * 0.95 - dome * 2) * CGFloat(square)
            let corner = max(dome + (9 - dome) * CGFloat(square), 0)
            let shape = Path(
                roundedRect: CGRect(x: center.x - side / 2, y: center.y - side / 2 + CGFloat(press) * 1.5, width: side, height: side),
                cornerRadius: min(corner, side / 2)
            )
            let shine = CGPoint(x: center.x - dome * 0.3, y: center.y - dome * 0.44)
            func fill(_ stops: [Gradient.Stop], opacity: Double) {
                guard opacity > 0 else { return }
                var layer = context
                layer.opacity = min(opacity, 1)
                layer.fill(shape, with: .radialGradient(Gradient(stops: stops), center: shine, startRadius: 0, endRadius: dome * 1.45))
            }
            fill([
                .init(color: .white, location: 0), .init(color: Color(hex: 0xD8D8DD), location: 0.3),
                .init(color: Color(hex: 0x8E8E95), location: 0.72), .init(color: Color(hex: 0x5A5A60), location: 1),
            ], opacity: 1 - video)
            fill([
                .init(color: Color(hex: 0xFF9A9C), location: 0), .init(color: CameraColors.record, location: 0.45),
                .init(color: Color(hex: 0x9A1F22), location: 1),
            ], opacity: video)
            if press > 0 { context.fill(shape, with: .color(.black.opacity(0.18 * press))) }
        }
        .accessibilityHidden(true)
    }
}

/// Photo and Video. A swipe left on it chooses Video, and right Photo.
struct ModePill: View {
    let mode: CaptureMode
    let isEnabled: Bool
    let onChoose: (CaptureMode) -> Void

    var body: some View {
        HStack(spacing: 2) {
            button(.photo, "camera.fill", "Photo")
            button(.video, "video.fill", "Video")
        }
        .padding(4)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 22))
        .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { value in
            guard isEnabled, abs(value.translation.width) > 20 else { return }
            onChoose(value.translation.width < 0 ? .video : .photo)
        })
    }

    private func button(_ choice: CaptureMode, _ icon: String, _ name: String) -> some View {
        let isSelected = choice == mode
        return Button { onChoose(choice) } label: {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(isSelected ? Palette.softWhite : Palette.muted)
                .frame(width: 54, height: 40)
                .background(isSelected ? Palette.panelRaised : .clear, in: RoundedRectangle(cornerRadius: 20))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Close and flip.
struct RoundPanelButton: View {
    let icon: String
    let label: String
    var isEnabled = true
    var turn = 0.0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .rotationEffect(.degrees(turn))
                .foregroundStyle(isEnabled ? Palette.softWhite : Palette.muted)
                .frame(width: 48, height: 48)
                .background(Palette.panel, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }
}

/// The round dark chips along the bottom of the viewfinder.
struct ViewfinderChip<Content: View>: View {
    let label: String
    let width: CGFloat
    var isEnabled = true
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button(action: action) {
            content()
                .frame(width: width, height: 40)
                .background(CameraColors.chip, in: Capsule())
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }
}

/// Darkens what won't be saved, with a white frame and its name around the rest.
struct FrameLinesOverlay: View {
    let scale: Double
    let label: String

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width * CGFloat(scale), height = geo.size.height * CGFloat(scale)
            let frame = CGRect(x: (geo.size.width - width) / 2, y: (geo.size.height - height) / 2, width: width, height: height)
            Path { path in
                path.addRect(CGRect(origin: .zero, size: geo.size))
                path.addRoundedRect(in: frame, cornerSize: CGSize(width: 14, height: 14))
            }
            .fill(Palette.ink.opacity(0.38), style: FillStyle(eoFill: true))
            RoundedRectangle(cornerRadius: 14)
                .stroke(Palette.softWhite.opacity(0.95), lineWidth: 2)
                .frame(width: width, height: height)
                .position(x: frame.midX, y: frame.midY)
            Text(label)
                .scaledFont(12, weight: .heavy)
                .frame(maxWidth: .infinity)
                .offset(y: max(frame.minY - 22, 4))
                .accessibilityLabel("Frame lines, like a \(label) lens")
        }
        .allowsHitTesting(false)
    }
}

/// Lines at each third.
struct ThirdsGrid: View {
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for index in 1...2 {
                let x = size.width * CGFloat(index) / 3, y = size.height * CGFloat(index) / 3
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(.white.opacity(0.22)), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Lime when the iPhone is level.
struct LevelLine: View {
    let reading: LevelReading

    var body: some View {
        GeometryReader { geo in
            if !reading.isFlat {
                Capsule()
                    .fill(reading.isLevel ? Palette.lime : Palette.softWhite.opacity(0.85))
                    .frame(width: geo.size.width * 0.4, height: 2)
                    .rotationEffect(.degrees(reading.isLevel ? 0 : -reading.tilt))
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Pops in where the user tapped, then fades.
struct FocusRing: View {
    @State private var scale = 1.4
    @State private var opacity = 1.0

    var body: some View {
        Circle()
            .strokeBorder(Palette.softWhite.opacity(0.9), lineWidth: 2)
            .frame(width: 46, height: 46)
            .scaleEffect(scale)
            .opacity(opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { scale = 1 }
                try? await Task.sleep(for: .milliseconds(1100))
                withAnimation(.easeOut(duration: 0.3)) { opacity = 0 }
            }
    }
}

/// How long the video is, in red.
struct RecordPill: View {
    let seconds: Int

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(.white).frame(width: 7, height: 7)
            Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                .scaledFont(13, weight: .heavy)
                .monospacedDigit()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(CameraColors.record, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement()
        .accessibilityLabel("Recording, \(seconds) seconds")
    }
}

/// "Saved"
struct CameraToast: View {
    let text: String

    var body: some View {
        Text(text)
            .scaledFont(14, weight: .bold)
            .multilineTextAlignment(.center)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Palette.softWhite, in: RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 20)
            .allowsHitTesting(false)
    }
}

/// A calm full-screen message, for a missing camera or missing permission.
struct CameraMessage: View {
    let title: String
    var button: String?
    var action: () -> Void = {}
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Palette.panelRaised)
                    .padding(.bottom, 20)
                    .accessibilityHidden(true)
                Text(title).scaledFont(18, weight: .bold).multilineTextAlignment(.center)
                if let button {
                    Button(action: action) {
                        Text(button)
                            .scaledFont(16, weight: .heavy)
                            .foregroundStyle(Palette.ink)
                            .frame(width: 220, height: 54)
                            .background(Palette.softWhite, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 24)
                }
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            RoundPanelButton(icon: "xmark", label: "Close camera", action: onClose).padding(18)
        }
    }
}
