import AVFoundation
import Photos
import SwiftUI
import UIKit

/// Video page: poster + big play button; while playing, tap toggles pause and a control row shows
/// play/pause, time, scrubber and speed (Android video overlay). Uses AVPlayerLayer so swipes still work.
struct StageVideoView: View {
    let asset: PHAsset
    @Binding var isPlaying: Bool
    var showsInfo: Bool
    var title: String
    var subtitle: String

    @Environment(PhotoLibrary.self) private var library
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var current: Double = 0
    @State private var duration: Double = 0
    @State private var speed: Float = 1
    @State private var timeObserver: Any?
    @State private var feedbackIcon: String?

    var body: some View {
        ZStack {
            AssetImage(asset: asset, contentMode: .fit, pointSize: nil)
                .opacity(player == nil ? 1 : 0)
            if let player {
                PlayerLayerView(player: player)
            }
            if player == nil && !failed {
                Button { Task { await start() } } label: {
                    Image(systemName: "play.fill")
                        .scaledFont(30)
                        .frame(width: 66, height: 66)
                        .background(Color.black.opacity(0.45), in: Circle())
                }
                .accessibilityLabel("Play video")
            }
            if let feedbackIcon {
                Image(systemName: feedbackIcon)
                    .scaledFont(30)
                    .frame(width: 70, height: 70)
                    .background(Palette.ink.opacity(0.6), in: Circle())
                    .transition(.opacity)
            }
            if failed {
                VStack(spacing: 8) {
                    Text("Video couldn't play").scaledFont(14, weight: .semibold)
                    Button("Retry") { failed = false; Task { await start() } }.foregroundStyle(Palette.lime)
                }
                .padding()
                .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
            }
            if showsInfo {
                controls
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { togglePlay() }
        .onDisappear { stop() }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer()
            Text(title).scaledFont(14, weight: .semibold).lineLimit(1)
            Text(subtitle).scaledFont(11).foregroundStyle(Palette.muted).lineLimit(1)
            if player != nil {
                HStack(spacing: 10) {
                    Button { togglePlay() } label: {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill").scaledFont(16).frame(width: 42, height: 42)
                    }
                    .accessibilityLabel(isPlaying ? "Pause" : "Play")
                    Text(Formatting.duration(current)).scaledFont(11).monospacedDigit()
                    Slider(value: Binding(get: { current }, set: { seek(to: $0) }), in: 0...max(duration, 0.1))
                        .tint(Palette.lime)
                    Text(Formatting.duration(duration)).scaledFont(11).monospacedDigit()
                    Menu {
                        ForEach([Float(0.5), 1, 1.5, 2], id: \.self) { value in
                            Button(value == 1 ? "Normal speed" : "\(value.formatted())× speed") { setSpeed(value) }
                        }
                    } label: {
                        Text("\(speed.formatted())×").scaledFont(12, weight: .semibold)
                    }
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 88)
        .padding(.bottom, MyRollTabBar.height + 30)
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, Color.black.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                .frame(height: 220)
                .allowsHitTesting(false)
        }
    }

    private func togglePlay() {
        guard let player else {
            Task { await start() }
            return
        }
        if isPlaying { player.pause() } else { player.rate = speed }
        isPlaying.toggle()
        let icon = isPlaying ? "play.fill" : "pause.fill"
        withAnimation { feedbackIcon = icon }
        Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            withAnimation { if feedbackIcon == icon { feedbackIcon = nil } }
        }
    }

    private func start() async {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        let item: AVPlayerItem? = await withCheckedContinuation { continuation in
            library.imageManager.requestPlayerItem(forVideo: asset, options: options) { item, _ in
                continuation.resume(returning: item)
            }
        }
        guard let item else {
            failed = true
            return
        }
        let newPlayer = AVPlayer(playerItem: item)
        duration = asset.duration
        let total = duration
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { time in
            let seconds = time.seconds
            DispatchQueue.main.async {
                current = seconds
                if total > 0, seconds >= total - 0.05 { isPlaying = false }
            }
        }
        player = newPlayer
        newPlayer.rate = speed
        isPlaying = true
    }

    private func seek(to seconds: Double) {
        current = seconds
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func setSpeed(_ value: Float) {
        speed = value
        if isPlaying { player?.rate = value }
    }

    private func stop() {
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        isPlaying = false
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
