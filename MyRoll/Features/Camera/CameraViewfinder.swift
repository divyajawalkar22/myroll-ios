import AVFoundation
import AVKit
import SwiftUI

/// The live picture. It also listens to the volume buttons, which press the shutter from iOS 17.2 on.
struct CameraPreview: UIViewRepresentable {
    let session: CameraSession
    let onButton: () -> Void

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.onButton = onButton
        if let layer = view.layer as? AVSampleBufferDisplayLayer {
            layer.videoGravity = .resizeAspectFill
            session.show(on: layer)
        }
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) { view.onButton = onButton }

    final class PreviewView: UIView {
        var onButton: () -> Void = {}

        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = true
            if #available(iOS 17.2, *) {
                // iOS sends this only while the camera is running, and takes over the volume then.
                addInteraction(AVCaptureEventInteraction { [weak self] event in
                    if event.phase == .ended { self?.onButton() }
                })
            }
        }

        required init?(coder: NSCoder) { fatalError("Not used") }
    }
}

/// The rounded card with the live picture and everything drawn on it.
struct CameraViewfinder: View {
    let model: CameraModel
    let size: CGSize
    @Binding var isDialOpen: Bool
    let onTone: () -> Void

    @Environment(ProStore.self) private var pro
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pinchStart: Double?
    @State private var lastPinch = Date.distantPast
    @State private var blink = 0.0

    var body: some View {
        let settings = model.active, isLit = model.isVideoLightOn
        ZStack {
            Color.black
            CameraPreview(session: model.session) { model.shutter() }
                .accessibilityHidden(true)
            if let frozen = model.frozen {
                Image(uiImage: frozen)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 10)
                    .clipped()
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    .accessibilityHidden(true)
            }
            marks(settings, isLit)
            touchArea
            if model.focusCount > 0 {
                FocusRing()
                    .id(model.focusCount)
                    .position(x: model.focusPoint.x * size.width, y: model.focusPoint.y * size.height)
            }
            if isDialOpen {
                Text(CameraZoom.label(model.zoom))
                    .font(.system(size: 30, weight: .black))
                    .shadow(color: .black.opacity(0.7), radius: 10)
                    .accessibilityHidden(true)
            }
            if !isLit { bottomRow(settings) }
            messages
        }
        .overlay(alignment: .top) {
            if model.isRecording { RecordPill(seconds: model.recordedSeconds).padding(.top, isLit ? 8 : 14) }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .animation(.easeOut(duration: 0.24), value: model.frozen == nil)
        .animation(.easeOut(duration: 0.2), value: model.toast)
        .animation(.easeOut(duration: 0.2), value: model.countdown)
        .animation(.easeOut(duration: 0.15), value: isDialOpen)
        .onChange(of: model.shotCount) {
            guard !model.isScreenFlashOn else { return }
            blink = 0.85
            Task {
                // Drawn white once, so there is something to fade.
                try? await Task.sleep(for: .milliseconds(30))
                withAnimation(.easeOut(duration: 0.2)) { blink = 0 }
            }
        }
    }

    @ViewBuilder
    private func marks(_ settings: CameraSettings, _ isLit: Bool) -> some View {
        if settings.dateStamp { stamp(settings) }
        if settings.frameLines != .off { FrameLinesOverlay(scale: model.frameScale, label: settings.frameLines.label) }
        if settings.grid, !isLit { ThirdsGrid() }
        if settings.level, !isLit { CameraLevel(model: model) }
    }

    @ViewBuilder
    private var messages: some View {
        if let countdown = model.countdown {
            Text(verbatim: "\(countdown)")
                .font(.system(size: 96, weight: .black))
                .shadow(color: .black.opacity(0.5), radius: 12)
                .id(countdown)
                .transition(countdownTransition)
                .allowsHitTesting(false)
        }
        Color.white.opacity(blink).allowsHitTesting(false).accessibilityHidden(true)
        if let problem = model.problem { problemCard(problem) }
        if let toast = model.toast { CameraToast(text: toast).transition(.opacity) }
    }

    private var countdownTransition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 1.6).combined(with: .opacity), removal: .opacity)
    }

    /// Tap to focus, pinch to zoom, and swipe sideways between Photo and Video.
    private var touchArea: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(count: 1, coordinateSpace: .local) { place in
                model.focus(at: CGPoint(x: place.x / max(size.width, 1), y: place.y / max(size.height, 1)))
            }
            .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                let x = value.translation.width, y = value.translation.height
                guard pinchStart == nil, Date().timeIntervalSince(lastPinch) > 0.4, abs(x) > 56, abs(x) > abs(y) * 1.4 else { return }
                model.choose(x < 0 ? .video : .photo)
            })
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        let start = pinchStart ?? model.zoom
                        pinchStart = start
                        model.setZoom(start * Double(value.magnification))
                    }
                    .onEnded { _ in
                        pinchStart = nil
                        lastPinch = Date()
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Viewfinder")
            .accessibilityAction { model.focus(at: CGPoint(x: 0.5, y: 0.5)) }
    }

    /// Where the date will be printed.
    private func stamp(_ settings: CameraSettings) -> some View {
        let saved = CGSize(width: size.width * CGFloat(model.frameScale), height: size.height * CGFloat(model.frameScale))
        return StampPreview(text: CameraLook.stampText(Date()), side: min(saved.width, saved.height))
            .padding(DateStamp.margin(in: saved))
            .frame(width: saved.width, height: saved.height, alignment: .bottomTrailing)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func bottomRow(_ settings: CameraSettings) -> some View {
        ZStack {
            HStack(spacing: 6) {
                ViewfinderChip(label: "Frame lines \(settings.frameLines.label)", width: settings.frameLines == .off ? 40 : 64, isEnabled: !model.isBusy) {
                    pro.use(.frameLines) { model.settings.frameLines = settings.frameLines.next }
                } content: {
                    if settings.frameLines == .off {
                        Image(systemName: "viewfinder").font(.system(size: 17, weight: .medium))
                    } else {
                        Text(settings.frameLines.label).scaledFont(12, weight: .heavy).foregroundStyle(Palette.lime)
                    }
                }
                Spacer(minLength: 0)
                ViewfinderChip(label: "Temperature and tone", width: 40, action: onTone) {
                    Image(systemName: "thermometer.medium")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(settings.temperature != 0 || settings.tint != 0 || model.bias != 0 ? Palette.lime : Palette.softWhite)
                }
            }
            .opacity(isDialOpen ? 0 : 1)
            // Stays in place while the dial is open, because the finger is still on it.
            if let status = model.status, status.maximumZoom > status.minimumZoom {
                ZoomChips(
                    zoom: model.zoom, stops: model.stops, minimum: status.minimumZoom, maximum: status.maximumZoom,
                    onZoom: model.setZoom, isDialOpen: $isDialOpen
                )
                .opacity(isDialOpen ? 0.02 : 1)
                if isDialOpen { ZoomDial(zoom: model.zoom, minimum: status.minimumZoom, maximum: status.maximumZoom).transition(.opacity) }
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func problemCard(_ problem: CameraSession.Problem) -> some View {
        VStack(spacing: 14) {
            Text(problem.message).scaledFont(15, weight: .semibold).multilineTextAlignment(.center)
            if problem != .noCamera {
                Button(action: model.tryAgain) {
                    Text("Try again")
                        .scaledFont(13, weight: .bold)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 32)
                        .background(Palette.softWhite, in: Capsule())
                        .padding(6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.ink.opacity(0.85))
    }
}

/// Follows the motion sensor by itself, so the rest of the camera isn't redrawn 15 times a second.
private struct CameraLevel: View {
    let model: CameraModel
    var body: some View { LevelLine(reading: model.level) }
}

private struct StampPreview: View {
    let text: String
    /// The short side of what is saved, in points.
    let side: CGFloat
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let picture = DateStamp.image(text, textSize: Double(side * displayScale) * DateStamp.textShare)
        Image(uiImage: picture)
            .resizable()
            .frame(width: picture.size.width / displayScale, height: picture.size.height / displayScale)
    }
}
