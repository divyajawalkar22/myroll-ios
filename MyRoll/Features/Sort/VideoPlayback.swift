import AVFoundation
import Combine
import Observation
import Photos
import UIKit

/// Plays the video on screen in the sorter. One at a time: showing another item stops it.
@MainActor
@Observable
final class VideoPlayback {
    /// Nil until the user starts the video, and again when it ends.
    private(set) var player: AVPlayer?
    private(set) var isLoading = false
    private(set) var hasFailed = false
    /// The user wants it to play. It can still be loading.
    private(set) var isPlaying = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    /// Playing at 2× while a finger is held down.
    private(set) var isHeld = false
    /// Playing at 2× until the user turns it off.
    private(set) var isLocked = false
    private(set) var isScrubbing = false
    /// Picture for the moment under the finger.
    private(set) var preview: UIImage?

    @ObservationIgnored private var request = UUID()
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var watchers: [AnyCancellable] = []
    @ObservationIgnored private var resumesAfterScrub = false
    @ObservationIgnored private var resumesWhenActive = false
    @ObservationIgnored private var holdEnded = Date.distantPast
    @ObservationIgnored private var previews = VideoPreviews()

    /// Started, so the line and its caption are showing.
    var isActive: Bool { player != nil }
    /// The header, buttons and caption step aside.
    var hidesControls: Bool { isScrubbing || (isHeld && !isLocked) }
    var fraction: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }

    // MARK: Playing

    /// A tap: starts the video, or pauses and continues it.
    func tap(_ asset: PHAsset, soundOn: Bool) {
        // Lifting the finger after holding for 2× is not a tap.
        guard !isHeld, Date().timeIntervalSince(holdEnded) > 0.3 else { return }
        if player == nil {
            start(asset, soundOn: soundOn)
        } else {
            setPlaying(!isPlaying)
        }
    }

    func start(_ asset: PHAsset, soundOn: Bool) {
        guard !isLoading else { return }
        stop()
        isLoading = true
        let current = request
        Task {
            let item = await Self.playerItem(for: asset)
            guard current == request else { return }
            guard let item else {
                isLoading = false
                hasFailed = true
                return
            }
            // Before playing, so a muted video never interrupts the user's music.
            await StageAudio.use(sound: soundOn)
            guard current == request else { return }
            open(item, duration: asset.duration, soundOn: soundOn)
        }
    }

    private func open(_ item: AVPlayerItem, duration: Double, soundOn: Bool) {
        let player = AVPlayer(playerItem: item)
        player.isMuted = !soundOn
        self.duration = duration
        previews.open(item.asset)
        let interval = CMTime(seconds: VideoLine.tick(duration: duration), preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                self.position = time.seconds
                // It moves, so it has loaded.
                if self.isLoading, time.seconds > 0 { self.isLoading = false }
            }
        }
        watchers = [
            // Not `for await`: it takes one value at a time and can miss a quick change to ready or failed.
            item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self] status in
                MainActor.assumeIsolated {
                    switch status {
                    case .readyToPlay: self?.isLoading = false
                    case .failed: self?.fail()
                    default: break
                    }
                }
            },
            NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
                .receive(on: DispatchQueue.main).sink { [weak self] _ in
                    MainActor.assumeIsolated { self?.stop() }
                },
        ]
        self.player = player
        setPlaying(true)
    }

    private func setPlaying(_ plays: Bool) {
        isPlaying = plays
        if plays {
            player?.rate = isHeld || isLocked ? 2 : 1
        } else {
            player?.pause()
        }
    }

    func pause() {
        if isPlaying { setPlaying(false) }
    }

    /// Back to the still picture.
    func stop() {
        request = UUID()
        watchers.forEach { $0.cancel() }
        watchers = []
        if let player {
            player.pause()
            if let timeObserver { player.removeTimeObserver(timeObserver) }
            StageAudio.release()
        }
        timeObserver = nil
        player = nil
        previews.close()
        preview = nil
        isLoading = false
        hasFailed = false
        isPlaying = false
        isHeld = false
        isLocked = false
        isScrubbing = false
        resumesWhenActive = false
        position = 0
    }

    private func fail() {
        stop()
        hasFailed = true
    }

    /// The app went to the background or came back.
    func setAppActive(_ active: Bool) {
        if active {
            if resumesWhenActive { setPlaying(true) }
            resumesWhenActive = false
        } else if isPlaying {
            resumesWhenActive = true
            setPlaying(false)
        }
    }

    func setSound(_ on: Bool) {
        guard let player else { return }
        player.isMuted = !on
        Task { await StageAudio.use(sound: on) }
    }

    // MARK: 2×

    func hold(_ held: Bool) {
        guard isActive, held != isHeld else { return }
        isHeld = held
        if held {
            setPlaying(true)
        } else {
            holdEnded = Date()
            if isPlaying { setPlaying(true) }
        }
    }

    func setLocked(_ locked: Bool) {
        guard isActive, locked != isLocked else { return }
        isLocked = locked
        if isPlaying { setPlaying(true) }
    }

    // MARK: Moving along the line

    func beginScrubbing() {
        guard isActive, !isScrubbing else { return }
        resumesAfterScrub = isPlaying
        isScrubbing = true
        setPlaying(false)
    }

    func scrub(to fraction: Double) {
        guard isScrubbing else { return }
        position = fraction * duration
        previews.show(position, duration: duration) { [weak self] picture in
            guard let self, self.isScrubbing else { return }
            self.preview = picture
        }
    }

    func endScrubbing() {
        guard isScrubbing else { return }
        seek(to: fraction)
        isScrubbing = false
        preview = nil
        if resumesAfterScrub { setPlaying(true) }
    }

    func seek(to fraction: Double) {
        position = min(1, max(0, fraction)) * duration
        player?.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private nonisolated static func playerItem(for asset: PHAsset) async -> AVPlayerItem? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                continuation.resume(returning: item)
            }
        }
    }
}

/// How MyRoll shares the phone's sound. It never changes the volume.
private enum StageAudio {
    /// Changing the sound setup can take a moment, so it stays off the main thread.
    private static let queue = DispatchQueue(label: "com.myroll.stage-audio")

    /// Without sound, music from other apps keeps playing.
    static func use(sound: Bool) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                let session = AVAudioSession.sharedInstance()
                if sound {
                    try? session.setCategory(.playback, mode: .moviePlayback)
                } else {
                    try? session.setCategory(.ambient, options: .mixWithOthers)
                }
                try? session.setActive(true)
                continuation.resume()
            }
        }
    }

    /// Lets music that was paused continue.
    static func release() {
        queue.async { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}

/// Small pictures from a video, read on this iPhone while the user drags the line.
@MainActor
private final class VideoPreviews {
    private var quick: AVAssetImageGenerator?
    private var exact: AVAssetImageGenerator?
    private var task: Task<Void, Never>?
    private var shownStep: Int?
    private var cache: [Int: UIImage] = [:]

    func open(_ asset: AVAsset) {
        close()
        let any = CMTime.positiveInfinity
        quick = Self.generator(for: asset, tolerance: any)
        exact = Self.generator(for: asset, tolerance: .zero)
    }

    func close() {
        task?.cancel()
        task = nil
        quick = nil
        exact = nil
        shownStep = nil
        cache = [:]
    }

    /// Without a readable picture, only the time shows.
    func show(_ seconds: Double, duration: Double, onPicture: @escaping (UIImage) -> Void) {
        let length = VideoLine.previewStep(duration: duration)
        let step = Int(seconds / length)
        guard step != shownStep else { return }
        shownStep = step
        task?.cancel()
        if let ready = cache[step] { return onPicture(ready) }
        guard let quick, let exact else { return }
        let time = CMTime(seconds: Double(step) * length, preferredTimescale: 600)
        task = Task { [weak self] in
            if let picture = try? await quick.image(at: time).image, !Task.isCancelled {
                onPicture(UIImage(cgImage: picture))
            }
            // Once the finger rests, the exact moment replaces the nearest quick one.
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled, let picture = try? await exact.image(at: time).image, !Task.isCancelled else { return }
            let image = UIImage(cgImage: picture)
            if let self {
                if self.cache.count >= 24 { self.cache = [:] }
                self.cache[step] = image
            }
            onPicture(image)
        }
    }

    private static func generator(for asset: AVAsset, tolerance: CMTime) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        return generator
    }
}
