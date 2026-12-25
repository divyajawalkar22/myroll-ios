import AVFoundation
import SwiftUI

/// MyRoll Camera. Android equivalent: `CameraScreen.kt`.
struct CameraScreen: View {
    /// Something covers the camera, such as the last shot.
    let isCovered: Bool
    let onClose: () -> Void
    let onOpenShot: (String) -> Void

    @Environment(ProStore.self) private var pro
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var model: CameraModel?

    var body: some View {
        ZStack {
            CameraColors.background.ignoresSafeArea()
            if !CameraSession.hasCamera {
                CameraMessage(title: CameraSession.Problem.noCamera.message, onClose: onClose)
            } else {
                switch access {
                case .authorized:
                    if let model { CameraContent(model: model, onClose: onClose, onOpenShot: onOpenShot) }
                case .notDetermined:
                    EmptyView()
                case .restricted:
                    CameraMessage(title: "The camera is turned off on this iPhone, for example by Screen Time", onClose: onClose)
                default:
                    CameraMessage(title: "MyRoll needs the camera to take photos", button: "Open settings", action: openSettings, onClose: onClose)
                }
            }
        }
        .foregroundStyle(Palette.softWhite)
        // The controls have fixed places, like in Apple's camera.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityAction(.escape, onClose)
        .task {
            guard CameraSession.hasCamera else { return }
            if access == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .video)
                access = AVCaptureDevice.authorizationStatus(for: .video)
            }
            guard access == .authorized, !Task.isCancelled else { return }
            if model == nil { model = CameraModel() }
            run()
        }
        .onChange(of: scenePhase) {
            access = AVCaptureDevice.authorizationStatus(for: .video)
            run()
        }
        .onChange(of: isCovered) { run() }
        .onChange(of: pro.isPro) { model?.proChanged(pro.isPro) }
        .onDisappear { model?.close() }
    }

    /// The camera is on only while it can be seen. Control Center or a system question doesn't stop it.
    private func run() {
        if isCovered || scenePhase == .background {
            model?.close()
        } else if scenePhase == .active {
            model?.open(isPro: pro.isPro)
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

/// Name of the coordinates that the flying photo moves in.
private let cameraSpace = "camera"

private struct CameraContent: View {
    let model: CameraModel
    let onClose: () -> Void
    let onOpenShot: (String) -> Void

    private enum Sheet { case settings, tone }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheet: Sheet?
    @State private var lookBefore = CameraLook()
    @State private var isDialOpen = false
    @State private var flips = 0.0
    @State private var viewfinder = CGRect.zero
    @State private var corner = CGRect.zero
    @State private var cornerScale = 1.0

    var body: some View {
        let isLit = model.isVideoLightOn
        ZStack(alignment: .topLeading) {
            CameraColors.videoLight.ignoresSafeArea().opacity(isLit ? 1 : 0)
            VStack(spacing: 0) {
                topRow
                    .opacity(isLit ? 0 : 1)
                    .disabled(isLit)
                    .accessibilityHidden(isLit)
                card(isLit)
                shutterRow
                ModePill(mode: model.mode, isEnabled: !model.isBusy, onChoose: model.choose)
                    .padding(.top, 6)
                    .padding(.bottom, 14)
            }
            .accessibilityHidden(sheet != nil)
            if let flying = model.flying {
                FlyingShot(picture: flying, from: viewfinder, to: corner) { model.landed(flying) }.id(flying.id)
            }
            if let sheet {
                CameraSheet(onClose: { self.sheet = nil }) {
                    switch sheet {
                    case .settings: CameraSettingsSheet(model: model)
                    case .tone: CameraToneSheet(model: model, before: lookBefore)
                    }
                }
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
            // The whole screen is the flash for a selfie.
            if model.isScreenFlashOn { Color.white.ignoresSafeArea().accessibilityHidden(true) }
        }
        .coordinateSpace(.named(cameraSpace))
        .animation(.easeOut(duration: 0.26), value: isLit)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: sheet)
        .onChange(of: model.thumbnail) {
            guard model.thumbnail != nil, !reduceMotion else { return }
            Task {
                withAnimation(.easeOut(duration: 0.09)) { cornerScale = 1.18 }
                try? await Task.sleep(for: .milliseconds(90))
                withAnimation(.spring(response: 0.3, dampingFraction: 0.45)) { cornerScale = 1 }
            }
        }
    }

    // MARK: Top

    private var topRow: some View {
        let hasFlash = model.flashIsPossible, isFlashOn = hasFlash && model.active.flash
        return HStack {
            RoundPanelButton(icon: "xmark", label: "Close camera", action: onClose)
            Spacer()
            HStack(spacing: 4) {
                pillButton(isFlashOn ? "bolt.fill" : "bolt.slash.fill", isFlashOn ? "Flash on" : "Flash off", isLime: isFlashOn) {
                    model.settings.flash.toggle()
                }
                .disabled(!hasFlash || model.isBusy)
                .opacity(!hasFlash || model.isBusy ? 0.4 : 1)
                pillButton("ellipsis", "Camera settings", isLime: model.active.isManual) {
                    sheet = sheet == .settings ? nil : .settings
                }
            }
            .padding(4)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 16))
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    private func pillButton(_ icon: String, _ label: String, isLime: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(isLime ? Palette.lime : Palette.softWhite)
                .frame(width: 44, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Viewfinder

    private func card(_ isLit: Bool) -> some View {
        GeometryReader { geo in
            // While the screen is a light, the viewfinder is a small window at the top.
            let width = geo.size.width * (isLit ? 0.42 : 1)
            CameraViewfinder(
                model: model, size: Self.fit(CGFloat(model.active.aspect.ratio), in: CGSize(width: width - 12, height: geo.size.height - 12)),
                isDialOpen: $isDialOpen, onTone: openTone
            )
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(cameraSpace)) } action: { viewfinder = $0 }
            .padding(6)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 22))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLit ? .top : .center)
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.7), value: model.active.aspect)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: isLit)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private static func fit(_ ratio: CGFloat, in space: CGSize) -> CGSize {
        let width = max(min(space.width, space.height * ratio), 1)
        return CGSize(width: width, height: width / ratio)
    }

    private func openTone() {
        if sheet != .tone { lookBefore = CameraLook(model.active) }
        sheet = sheet == .tone ? nil : .tone
    }

    // MARK: Shutter

    private var shutterRow: some View {
        HStack {
            lastShot.frame(width: 84, alignment: .leading)
            Spacer(minLength: 0)
            ShutterButton(
                isVideo: model.isVideo, isRecording: model.isRecording, isEnabled: model.isReady && !model.isStarting,
                label: shutterLabel, shotCount: model.shotCount, action: model.shutter
            )
            Spacer(minLength: 0)
            RoundPanelButton(
                icon: "arrow.triangle.2.circlepath.camera.fill", label: model.isFront ? "Switch to back camera" : "Switch to front camera",
                isEnabled: model.status?.canFlip == true && !model.isBusy, turn: flips
            ) {
                model.flip()
                if !reduceMotion { withAnimation(.spring(response: 0.34, dampingFraction: 0.7)) { flips += 180 } }
            }
            .frame(width: 84, alignment: .trailing)
        }
        .padding(.horizontal, 24)
    }

    private var shutterLabel: String {
        if model.countdown != nil { return "Cancel timer" }
        if model.isRecording { return "Stop recording" }
        return model.isVideo ? "Start recording" : "Take photo"
    }

    private var lastShot: some View {
        Button { if let id = model.lastShotID { onOpenShot(id) } } label: {
            ZStack {
                Palette.panel
                if let thumbnail = model.thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill().frame(width: 54, height: 54)
                }
            }
            .frame(width: 54, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.panelRaised, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A photo that is still being saved has nothing to open yet.
        .allowsHitTesting(model.lastShotID != nil && model.savingCount == 0 && !model.isBusy)
        .scaleEffect(cornerScale)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(cameraSpace)) } action: { corner = $0 }
        .accessibilityLabel("Open last shot")
    }
}

/// The new photo flies into the corner.
private struct FlyingShot: View {
    let picture: CameraModel.FlyingPicture
    let from: CGRect
    let to: CGRect
    let onLand: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasLeft = false

    var body: some View {
        let place = hasLeft ? to : from
        Image(uiImage: picture.image)
            .resizable()
            .scaledToFill()
            .frame(width: max(place.width, 1), height: max(place.height, 1))
            .clipShape(RoundedRectangle(cornerRadius: hasLeft ? 14 : 17))
            .position(x: place.midX, y: place.midY)
            .opacity(reduceMotion ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                if !reduceMotion {
                    withAnimation(.easeInOut(duration: 0.43)) { hasLeft = true }
                    try? await Task.sleep(for: .milliseconds(430))
                }
                onLand()
            }
    }
}
