import AVFoundation
import SwiftUI

/// A video in the sorter: a still picture until the user taps it, then it plays without any buttons on top.
/// Tap pauses, holding plays at 2×, and pinch or double-tap zooms. Android equivalent: `VideoPreview`.
struct VideoPage: View {
    let item: MediaItem
    let isCurrent: Bool
    let video: VideoPlayback
    @Binding var soundOn: Bool
    @Binding var isZoomed: Bool
    @Binding var isPinching: Bool
    /// True while a held finger belongs to the video, so the sorter doesn't turn the page.
    @Binding var isHolding: Bool
    let accessibility: StageAccessibility

    private var isPlayingHere: Bool { isCurrent && video.isActive }

    var body: some View {
        ZStack {
            ZoomableMedia(contentSize: item.pixelSize, isCurrent: isCurrent, isZoomed: $isZoomed, isPinching: $isPinching) { _ in
                ZStack {
                    AssetImage(asset: item.asset, contentMode: .fit, pointSize: nil)
                    if isPlayingHere, let player = video.player { PlayerLayerView(player: player) }
                }
            } onTap: {
                video.tap(item.asset, soundOn: soundOn)
            }
            .modifier(HoldGesture(isEnabled: isPlayingHere && !isZoomed) { held in
                isHolding = held
                if held { Haptics.press() }
                video.hold(held)
            } onSlideUp: {
                Haptics.tick()
                video.setLocked(true)
            })
            .modifier(accessibility)
            .accessibilityAction { video.tap(item.asset, soundOn: soundOn) }
            .accessibilityHint(isPlayingHere && video.isPlaying ? "Pauses the video" : "Plays the video")
            .accessibilityActions {
                if isPlayingHere {
                    Button(video.isLocked ? "Normal speed" : "Play at 2× speed") { video.setLocked(!video.isLocked) }
                }
            }

            if isCurrent, video.hasFailed {
                failure
            } else if isCurrent, video.isLoading {
                ProgressView().controlSize(.large).tint(Palette.lime).allowsHitTesting(false)
            } else if !isPlayingHere || (!video.isPlaying && !video.isScrubbing) {
                playMark
                if isPlayingHere { soundButton.offset(y: -59) }
            }
        }
    }

    /// Taps go through to the video, so swipes can start here too.
    private var playMark: some View {
        Image(systemName: "play.fill")
            .scaledFont(26)
            .foregroundStyle(Palette.softWhite)
            .frame(width: 60, height: 60)
            .background(Palette.ink.opacity(0.6), in: Circle())
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var soundButton: some View {
        Button {
            soundOn.toggle()
            video.setSound(soundOn)
        } label: {
            Image(systemName: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .scaledFont(14)
                .foregroundStyle(Palette.softWhite)
                .frame(width: 34, height: 34)
                .background(Palette.ink.opacity(0.6), in: Circle())
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(soundOn ? "Turn video sound off" : "Turn video sound on")
    }

    private var failure: some View {
        VStack(spacing: 8) {
            Text("Video couldn't play").scaledFont(15, weight: .semibold)
            Text("If it is only in iCloud, check your internet connection and try again.")
                .scaledFont(12)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            Button("Try again") { video.start(item.asset, soundOn: soundOn) }
                .scaledFont(14, weight: .semibold)
                .foregroundStyle(Palette.lime)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 6)
        .background(Palette.panel.opacity(0.9), in: RoundedRectangle(cornerRadius: 20))
        .padding(24)
    }
}

/// The line under a started video, the caption above it, and what shows while dragging or holding.
struct VideoOverlay<Caption: View>: View {
    let video: VideoPlayback
    let videoSize: CGSize
    /// Room for the tab bar.
    let bottom: CGFloat
    @ViewBuilder let caption: () -> Caption

    var body: some View {
        VStack(spacing: 0) {
            if video.isLocked {
                Button { video.setLocked(false) } label: {
                    HStack(spacing: 6) {
                        Text("2× locked").scaledFont(15, weight: .bold)
                        Image(systemName: "xmark").scaledFont(12, weight: .bold)
                    }
                    .foregroundStyle(Palette.onLime)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 40)
                    .background(Palette.lime, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("2× speed. Back to normal speed")
                .padding(.top, 96)
            }
            Spacer(minLength: 0)
            // Never empty, so the hint has a place in full screen too.
            VStack(spacing: 0) { caption() }
                .frame(maxWidth: .infinity, minHeight: 1)
                .opacity(video.hidesControls ? 0 : 1)
                .overlay(alignment: .bottom) { hint }
            VideoSeekBar(video: video)
        }
        .padding(.bottom, bottom)
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                .frame(height: 260)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .animation(.easeOut(duration: 0.16), value: video.hidesControls)
    }

    @ViewBuilder
    private var hint: some View {
        if video.isScrubbing {
            VideoScrubPreview(video: video, size: VideoLine.previewSize(of: videoSize))
        } else if video.isHeld && !video.isLocked {
            HStack(spacing: 6) {
                Text("2×").scaledFont(15, weight: .bold)
                Image(systemName: "forward.fill").scaledFont(14).foregroundStyle(Palette.lime)
                Text("slide up to lock").scaledFont(13).foregroundStyle(Palette.muted)
            }
            .fixedSize()
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Palette.ink.opacity(0.77), in: Capsule())
            .allowsHitTesting(false)
        }
    }
}

/// The thin lime line. A tap jumps to that moment and a sideways drag moves along the video.
/// Up and down swipes that start here still turn the page.
private struct VideoSeekBar: View {
    let video: VideoPlayback
    /// The drag went up or down, so it belongs to the sorter.
    @State private var isPageSwipe = false
    @GestureState private var isTouching = false

    private var thickness: CGFloat { video.isScrubbing ? 7 : video.isPlaying ? 3 : 5 }

    var body: some View {
        GeometryReader { geo in
            let line = max(0, geo.size.width - VideoLine.inset * 2)
            let played = line * video.fraction
            let knob: CGFloat = video.isScrubbing ? 18 : 8
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.softWhite.opacity(0.32)).frame(width: line, height: thickness)
                Capsule().fill(Palette.lime).frame(width: played, height: thickness)
                Circle().fill(Palette.lime).frame(width: knob, height: knob).offset(x: played - knob / 2)
            }
            .padding(.horizontal, VideoLine.inset)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .animation(.easeOut(duration: 0.15), value: thickness)
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { video.seek(to: VideoLine.fraction(x: $0.location.x, width: geo.size.width)) })
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .updating($isTouching) { _, state, _ in state = true }
                    .onChanged { value in
                        guard !isPageSwipe else { return }
                        if !video.isScrubbing {
                            guard abs(value.translation.width) >= abs(value.translation.height) else {
                                isPageSwipe = true
                                return
                            }
                            video.beginScrubbing()
                        }
                        video.scrub(to: VideoLine.fraction(x: value.location.x, width: geo.size.width))
                    }
            )
        }
        .frame(height: VideoLine.touchHeight)
        .onChange(of: isTouching) {
            guard !isTouching else { return }
            isPageSwipe = false
            video.endScrubbing()
        }
        .accessibilityElement()
        .accessibilityLabel("Video position")
        .accessibilityValue("\(Formatting.duration(video.position)) of \(Formatting.duration(video.duration))")
        .accessibilityIdentifier("video-position")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: video.seek(to: video.fraction + 0.05)
            case .decrement: video.seek(to: video.fraction - 0.05)
            @unknown default: break
            }
        }
    }
}

/// The small picture and time above the finger while it drags the line.
private struct VideoScrubPreview: View {
    let video: VideoPlayback
    let size: CGSize

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 6) {
                ZStack {
                    Palette.panel
                    if let picture = video.preview { Image(uiImage: picture).resizable().scaledToFill() }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.softWhite, lineWidth: 2) }
                Text(Formatting.duration(video.position))
                    .scaledFont(15, weight: .bold)
                    .monospacedDigit()
                    .shadow(color: .black, radius: 3)
            }
            .offset(x: VideoLine.previewX(fraction: video.fraction, previewWidth: size.width, width: geo.size.width))
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: size.height + 40)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Press and hold without moving. Taps, swipes and pinches keep working as usual.
struct HoldGesture: ViewModifier {
    private struct Hold: Equatable {
        var isDown = false
        var lift: CGFloat = 0
    }

    let isEnabled: Bool
    let onHold: (Bool) -> Void
    var onSlideUp: () -> Void = {}
    @GestureState private var hold = Hold()
    @State private var slidUp = false

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.4, maximumDistance: 10)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .updating($hold) { value, state, _ in
                        if case .second(true, let drag) = value {
                            state = Hold(isDown: true, lift: -(drag?.translation.height ?? 0))
                        }
                    },
                including: isEnabled ? .all : .subviews
            )
            .onChange(of: hold.isDown) {
                slidUp = false
                onHold(hold.isDown)
            }
            .onChange(of: hold.lift) {
                guard hold.lift > 56, !slidUp else { return }
                slidUp = true
                onSlideUp()
            }
    }

    init(isEnabled: Bool, onHold: @escaping (Bool) -> Void, onSlideUp: @escaping () -> Void = {}) {
        self.isEnabled = isEnabled
        self.onHold = onHold
        self.onSlideUp = onSlideUp
    }
}

/// AVPlayerLayer without built-in controls, so the stage's swipe gestures keep working on videos.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.isUserInteractionEnabled = false
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}
