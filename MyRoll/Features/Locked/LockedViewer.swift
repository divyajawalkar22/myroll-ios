import AVFoundation
import SwiftUI

/// Locked items full screen. Swipe sideways for the next one. Android equivalent: `LockedViewer`.
struct LockedViewer: View {
    let onClose: () -> Void
    let onUnlock: (LockedItem) -> Void
    let onDelete: (LockedItem) -> Void

    @Environment(LockedStore.self) private var store
    @State private var currentID: String?
    @State private var isZoomed = false
    @State private var isPinching = false

    init(startID: String, onClose: @escaping () -> Void, onUnlock: @escaping (LockedItem) -> Void, onDelete: @escaping (LockedItem) -> Void) {
        self.onClose = onClose
        self.onUnlock = onUnlock
        self.onDelete = onDelete
        _currentID = State(initialValue: startID)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Palette.stage.ignoresSafeArea()
            GeometryReader { geo in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(store.items) { item in
                            page(item).frame(width: geo.size.width, height: geo.size.height)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $currentID)
                .scrollDisabled(isZoomed || isPinching)
                .scrollIndicators(.hidden)
            }
            .ignoresSafeArea()
            controls
        }
        .onChange(of: currentID) { isZoomed = false }
        .onChange(of: store.items) {
            // Closes after the item on screen was unlocked or deleted, like on Android.
            if current == nil { onClose() }
        }
    }

    private var current: LockedItem? { store.items.first { $0.id == currentID } }

    @ViewBuilder
    private func page(_ item: LockedItem) -> some View {
        let isCurrent = item.id == currentID
        if item.isVideo {
            LockedVideoPage(item: item, isCurrent: isCurrent)
        } else {
            LockedPhotoPage(item: item, isCurrent: isCurrent, isZoomed: $isZoomed, isPinching: $isPinching)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button(action: onClose) { icon("chevron.left") }.accessibilityLabel("Close")
            Spacer()
            if let current {
                Button { onDelete(current) } label: { icon("trash") }.accessibilityLabel("Delete permanently")
                UnlockPill { onUnlock(current) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .scaledFont(17, weight: .semibold)
            .frame(width: 44, height: 44)
            .background(Palette.ink.opacity(0.6), in: Circle())
    }
}

private struct LockedPhotoPage: View {
    let item: LockedItem
    let isCurrent: Bool
    @Binding var isZoomed: Bool
    @Binding var isPinching: Bool
    @Environment(LockedStore.self) private var store
    @State private var picture: UIImage?
    @State private var hasFailed = false

    var body: some View {
        ZoomableMedia(
            contentSize: CGSize(width: max(1, item.details.width), height: max(1, item.details.height)),
            isCurrent: isCurrent, isZoomed: $isZoomed, isPinching: $isPinching
        ) { _ in
            if let picture {
                Image(uiImage: picture).resizable().scaledToFit()
            } else if hasFailed {
                Text("This photo can’t be shown. You can still unlock it.").scaledFont(13).foregroundStyle(Palette.muted)
            } else {
                ProgressView().tint(Palette.muted)
            }
        }
        .task(id: item.id) {
            let found = await store.fullPicture(of: item)
            guard !Task.isCancelled else { return }
            picture = found
            hasFailed = found == nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Locked photo")
    }
}

/// The first picture with a play button. Playing decrypts the video piece by piece.
///
/// Uses its own controls: Apple's would add a full-screen button and show it outside the cover for the app switcher.
private struct LockedVideoPage: View {
    let item: LockedItem
    let isCurrent: Bool
    @Environment(LockedStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var playback = LockedPlayback()

    var body: some View {
        ZStack {
            if let player = playback.player {
                PlayerLayerView(player: player)
            } else {
                LockedPicture(item: item, side: 1280, fills: false)
            }
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { toggle() }
            if !playback.isPlaying {
                Button(action: toggle) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 28))
                        .frame(width: 68, height: 68)
                        .background(Palette.ink.opacity(0.6), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play video")
            }
            if playback.player != nil {
                HStack(spacing: 10) {
                    Text(Formatting.duration(playback.position))
                    Slider(value: Binding(get: { playback.position }, set: { playback.seek(to: $0) }),
                           in: 0...max(0.1, item.details.duration),
                           onEditingChanged: { playback.setScrubbing($0) })
                    .tint(Palette.lime)
                    .accessibilityLabel("Video position")
                    Text(Formatting.duration(item.details.duration))
                }
                .scaledFont(12, weight: .medium)
                .monospacedDigit()
                .padding(.horizontal, 20)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 44)
            }
            if playback.hasFailed {
                Text("This video can’t be played. You can still unlock it.")
                    .scaledFont(13)
                    .foregroundStyle(Palette.muted)
                    .offset(y: 64)
            }
        }
        .onChange(of: isCurrent) { if !isCurrent { playback.stop() } }
        .onChange(of: scenePhase) { if scenePhase != .active { playback.pause() } }
        .onDisappear { playback.stop() }
    }

    private func toggle() {
        if playback.player == nil, let video = store.video(of: item) {
            playback.start(video)
        } else {
            playback.toggle()
        }
    }
}

@MainActor
@Observable
private final class LockedPlayback {
    private(set) var player: AVPlayer?
    private(set) var isPlaying = false
    private(set) var hasFailed = false
    private(set) var position: Double = 0
    @ObservationIgnored private var video: LockedVideo?
    @ObservationIgnored private var timer: Any?
    @ObservationIgnored private var endWatcher: NSObjectProtocol?
    @ObservationIgnored private var isScrubbing = false

    func start(_ video: LockedVideo) {
        stop()
        self.video = video
        let item = AVPlayerItem(asset: video.asset)
        let player = AVPlayer(playerItem: item)
        // A private video is never sent to a TV by itself.
        player.allowsExternalPlayback = false
        self.player = player
        timer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self, weak item] time in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                self.position = time.seconds
                if item?.status == .failed {
                    self.stop()
                    self.hasFailed = true
                }
            }
        }
        endWatcher = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        isPlaying = true
        Task {
            await StageAudio.use(sound: true)
            if self.player === player, self.isPlaying { player.play() }
            // A video that can't be opened never moves, so its timer stays silent.
            guard (try? await video.asset.load(.isPlayable)) != true, self.player === player else { return }
            self.stop()
            self.hasFailed = true
        }
    }

    func toggle() {
        guard let player else { return }
        isPlaying.toggle()
        if isPlaying { player.play() } else { player.pause() }
    }

    func pause() {
        guard isPlaying, player != nil else { return }
        player?.pause()
        isPlaying = false
    }

    func setScrubbing(_ scrubbing: Bool) {
        isScrubbing = scrubbing
        if scrubbing { player?.pause() } else if isPlaying { player?.play() }
    }

    func seek(to seconds: Double) {
        position = seconds
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func stop() {
        hasFailed = false
        guard let player else { return }
        player.pause()
        if let timer { player.removeTimeObserver(timer) }
        if let endWatcher { NotificationCenter.default.removeObserver(endWatcher) }
        timer = nil
        endWatcher = nil
        self.player = nil
        video = nil
        isPlaying = false
        isScrubbing = false
        position = 0
        StageAudio.release()
    }
}
