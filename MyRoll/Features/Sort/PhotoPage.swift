import PhotosUI
import SwiftUI

/// A photo in the sorter. Holding a Live Photo plays it. Android equivalent: `MediaDisplayImage` + `LivePhoto`.
struct PhotoPage: View {
    let item: MediaItem
    let isCurrent: Bool
    @Binding var isZoomed: Bool
    @Binding var isPinching: Bool
    /// True while a held finger belongs to the photo, so the sorter doesn't turn the page.
    @Binding var isHolding: Bool
    let accessibility: StageAccessibility

    @State private var livePhoto: PHLivePhoto?
    @State private var isHeld = false
    /// Started by VoiceOver, which can't hold. Plays once.
    @State private var playsOnce = false

    private var isLive: Bool { isCurrent && item.isLivePhoto }
    private var isPlaying: Bool { isLive && (isHeld || playsOnce) }

    var body: some View {
        ZoomableMedia(contentSize: item.pixelSize, isCurrent: isCurrent, isZoomed: $isZoomed, isPinching: $isPinching) { scale in
            ZStack {
                AssetImage(asset: item.asset, contentMode: .fit, pointSize: nil, longestSide: scale > 2 ? 4096 : 2400)
                if isLive, let livePhoto {
                    LivePhotoPlayer(photo: livePhoto, isPlaying: isPlaying) { playsOnce = false }
                        .opacity(isPlaying ? 1 : 0)
                        .animation(.easeOut(duration: isPlaying ? 0.12 : 0.24), value: isPlaying)
                }
            }
        }
        .modifier(HoldGesture(isEnabled: isLive && !isZoomed) { held in
            isHeld = held
            isHolding = held
            if held { Haptics.press() }
        })
        .modifier(accessibility)
        .accessibilityActions {
            if isLive { Button("Play Live Photo") { playsOnce = true } }
        }
        .task(id: isLive) {
            guard isLive, livePhoto == nil else { return }
            // Only once the photo has settled, so quick swipes don't load every moving part.
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            livePhoto = await PhotoReader.livePhoto(of: item.asset)
        }
        .onChange(of: isCurrent) {
            guard !isCurrent else { return }
            livePhoto = nil
            isHeld = false
            playsOnce = false
        }
    }
}

/// The moving part of a Live Photo, without sound. It repeats while the finger stays down.
private struct LivePhotoPlayer: UIViewRepresentable {
    let photo: PHLivePhoto
    let isPlaying: Bool
    let onEnd: () -> Void

    final class Coordinator: NSObject, PHLivePhotoViewDelegate {
        var isPlaying = false
        var onEnd: () -> Void = {}

        func livePhotoView(_ view: PHLivePhotoView, didEndPlaybackWith style: PHLivePhotoViewPlaybackStyle) {
            onEnd()
            DispatchQueue.main.async { [self] in
                if isPlaying { view.startPlayback(with: .full) }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        view.isMuted = true
        // The sorter has its own hold gesture, which knows about zooming and swiping.
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: PHLivePhotoView, context: Context) {
        context.coordinator.onEnd = onEnd
        if view.livePhoto !== photo { view.livePhoto = photo }
        guard context.coordinator.isPlaying != isPlaying else { return }
        context.coordinator.isPlaying = isPlaying
        if isPlaying { view.startPlayback(with: .full) } else { view.stopPlayback() }
    }

    /// Fills the screen like the still picture under it.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PHLivePhotoView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

/// "LIVE", under the header.
struct LivePhotoBadge: View {
    let isActive: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "livephoto").scaledFont(13, weight: .medium)
            Text("LIVE").scaledFont(11, weight: .semibold).kerning(0.8)
        }
        .foregroundStyle(Palette.softWhite.opacity(isActive ? 1 : 0.86))
        .padding(.leading, 7)
        .padding(.trailing, 9)
        .padding(.vertical, 4)
        .background(Palette.ink.opacity(0.6), in: Capsule())
        .accessibilityElement()
        .accessibilityLabel("Live Photo. Touch and hold the photo to play it.")
        .allowsHitTesting(false)
    }
}
