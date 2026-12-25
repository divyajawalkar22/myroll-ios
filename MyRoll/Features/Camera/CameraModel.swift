import AudioToolbox
import AVFoundation
import CoreMotion
import Observation
import SwiftUI

/// The camera screen's state and actions. Android equivalent: `CameraContent` in `CameraScreen.kt`.
@MainActor
@Observable
final class CameraModel {
    /// Everything the user chose, also for tools that need Pro.
    var settings: CameraSettings {
        didSet { if settings != oldValue { settingsChanged() } }
    }
    private(set) var mode = CaptureMode.photo
    private(set) var status: CameraSession.Status?
    private(set) var problem: CameraSession.Problem?
    private(set) var zoom = 1.0
    private(set) var bias = 0.0
    private(set) var level = LevelReading()

    private(set) var isRecording = false
    private(set) var isStarting = false
    private(set) var recordedSeconds = 0
    private(set) var countdown: Int?
    private(set) var toast: String?
    /// Photos still being taken or saved.
    private(set) var savingCount = 0

    /// The corner picture and the item it opens.
    private(set) var thumbnail: UIImage?
    private(set) var lastShotID: String?
    /// Counts photos, for the lever and the white blink.
    private(set) var shotCount = 0
    private(set) var flying: FlyingPicture?
    /// The last picture of the previous lens, shown until the next one draws.
    private(set) var frozen: UIImage?
    /// The whole screen is white, as the light for a selfie.
    private(set) var isScreenFlashOn = false
    private(set) var focusPoint = CGPoint.zero
    private(set) var focusCount = 0

    struct FlyingPicture: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    let session = CameraSession()
    @ObservationIgnored private var isPro = false
    @ObservationIgnored private var isOnScreen = false
    @ObservationIgnored private var appliedSetup = CameraSession.Setup()
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var freezeTask: Task<Void, Never>?
    @ObservationIgnored private var video: ShotRecipe?
    @ObservationIgnored private var stopsWhenStarted = false
    @ObservationIgnored private var askedForSound = false
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var gravity: CMAcceleration?
    /// Read in the background, because iOS can take a moment to answer.
    @ObservationIgnored private var freeSpace: Int64?
    @ObservationIgnored private let light = ScreenLight()
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = CameraSettings.load(from: defaults)
        session.onEvent = { [weak self] event in self?.handle(event) }
    }

    /// The settings that are really used. Locked tools stay off.
    var active: CameraSettings { settings.allowed(isPro: isPro) }
    var isReady: Bool { status != nil && problem == nil }
    var isVideo: Bool { mode == .video }
    var isFront: Bool { status?.front ?? settings.front }
    var isBusy: Bool { isRecording || isStarting }
    var frameScale: Double { active.frameLines.scale(baseFocal: status?.baseFocal ?? 26, zoom: zoom) }
    /// The screen lights the face while recording a selfie video.
    var isVideoLightOn: Bool { isFront && active.flash && isVideo && isRecording }
    var flashIsPossible: Bool { isFront || (isVideo ? status?.hasTorch : status?.hasFlash) ?? false }
    var stops: [Double] { status.map { CameraZoom.stops($0.lenses, maximum: $0.maximumZoom) } ?? [] }

    /// Shutter speed and ISO can change during a video only when that needs no other lens.
    var canSetExposure: Bool { !isBusy || (status?.isOneLens ?? false && (active.isManual || status?.lenses.count == 1)) }

    // MARK: Opening and closing

    func open(isPro: Bool) {
        self.isPro = isPro
        guard !isOnScreen else { return }
        isOnScreen = true
        apply()
        session.start(setup)
        followLevel()
        Task { await readFreeSpace() }
    }

    private func readFreeSpace() async {
        freeSpace = await Task.detached { FreeSpace.available }.value
    }

    /// Stops everything at once. A running video is saved, and so are photos that are still being taken.
    func close() {
        guard isOnScreen else { return }
        isOnScreen = false
        cancelCountdown()
        stopRecording()
        session.stop()
        motion.stopAccelerometerUpdates()
        endScreenFlash()
        light.releaseAll()
        settings.save(to: defaults)
    }

    func proChanged(_ isPro: Bool) {
        guard isPro != self.isPro else { return }
        self.isPro = isPro
        settingsChanged()
    }

    func tryAgain() {
        problem = nil
        session.start(setup)
    }

    private var setup: CameraSession.Setup {
        CameraSession.Setup(
            front: settings.front, mode: mode, wideVideo: isVideo && settings.aspect == .ratio9x16,
            fps60: isVideo && settings.fps60, manual: active.isManual
        )
    }

    private func settingsChanged() {
        settings.save(to: defaults)
        guard isOnScreen else { return }
        apply()
        followLevel()
    }

    /// Tells the camera about the settings. Lens and format stay the same during a video.
    private func apply() {
        let settings = active, next = setup
        session.look = CameraLook(settings)
        session.setLight(isVideo && settings.flash && !isFront)
        guard !isBusy else { return session.setManual(shutter: settings.shutter, iso: settings.iso) }
        if next != appliedSetup {
            if status != nil { freeze() }
            appliedSetup = next
            session.change(next)
        }
        session.setManual(shutter: settings.shutter, iso: settings.iso)
    }

    private func handle(_ event: CameraSession.Event) {
        switch event {
        case .running(let status, let device):
            if self.status?.front != status.front || rotation == nil { bias = 0; session.setBias(0) }
            self.status = status
            zoom = status.zoom
            rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
            if settings.front != status.front {
                settings.front = status.front
            }
            session.setLight(isVideo && active.flash && !status.front)
        case .firstPicture: unfreeze(after: 0.12)
        case .problem(let problem):
            self.problem = problem
            if problem != nil { unfreeze(after: 0) }
        case .interrupted:
            cancelCountdown()
            stopRecording()
        case .warm: show("Your iPhone is getting hot", seconds: 2.5)
        case .soundLost: show("The sound stopped. Still recording.", seconds: 2.5)
        }
    }

    // MARK: Messages

    func show(_ text: String, seconds: Double = 1.4) {
        toastTask?.cancel()
        toast = text
        UIAccessibility.post(notification: .announcement, argument: text)
        toastTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { toast = nil }
        }
    }

    private func freeze() {
        guard let picture = session.snapshot(ratio: settings.aspect.ratio) else { return }
        frozen = picture
        // In case the next camera never draws.
        unfreeze(after: 2.5)
    }

    private func unfreeze(after seconds: Double) {
        freezeTask?.cancel()
        guard frozen != nil else { return }
        freezeTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { frozen = nil }
        }
    }

    // MARK: Controls

    func setZoom(_ value: Double) {
        guard let status else { return }
        zoom = min(max(value, status.minimumZoom), status.maximumZoom)
        session.setZoom(zoom)
    }

    /// `point` is a share of the viewfinder.
    func focus(at point: CGPoint) {
        guard isReady else { return }
        focusPoint = point
        focusCount += 1
        session.focus(at: point, ratio: settings.aspect.ratio)
    }

    func setBias(_ value: Double) {
        let most = status?.maximumBias ?? 0
        bias = min(max(value, -most), most)
        session.setBias(bias)
    }

    func resetAll() {
        settings = settings.reset()
        setBias(0)
        show("Back to default")
    }

    func flip() {
        guard !isBusy, status?.canFlip == true else { return }
        cancelCountdown()
        settings.front = !isFront
    }

    func choose(_ next: CaptureMode) {
        guard next != mode, !isBusy else { return }
        cancelCountdown()
        mode = next
        apply()
        if next == .video { askForSound() }
    }

    /// Asks once, the first time Video is chosen. Without the microphone, videos are silent.
    private func askForSound() {
        guard !askedForSound else { return }
        askedForSound = true
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            Task {
                if await !AVCaptureDevice.requestAccess(for: .audio) { show("Recording without sound", seconds: 2) }
            }
        default: show("Recording without sound", seconds: 2)
        }
    }

    // MARK: The shutter

    func shutter() {
        if countdownTask != nil { return cancelCountdown() }
        if isRecording { return stopRecording() }
        guard !isStarting, isReady, isOnScreen else { return }
        let seconds = settings.timer.rawValue
        guard seconds > 0 else { return fire() }
        countdownTask = Task {
            for left in stride(from: seconds, to: 0, by: -1) {
                countdown = left
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
            }
            countdown = nil
            countdownTask = nil
            fire()
        }
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
    }

    private func fire() {
        if isVideo { startRecording() } else { takePhoto() }
    }

    /// How the iPhone is held: 90 is upright.
    private var angle: CGFloat { rotation?.videoRotationAngleForHorizonLevelCapture ?? 90 }

    /// Clockwise turns from upright. A mirrored picture turns the other way.
    nonisolated static func quarterTurns(angle: Double, isMirrored: Bool) -> Int {
        let turns = Int(((angle - 90) / 90).rounded()) * (isMirrored ? -1 : 1)
        return ((turns % 4) + 4) % 4
    }

    private var isSilent: Bool { !settings.shutterSound && status?.canBeSilent == true }

    private func takePhoto() {
        guard savingCount < 3 else { return show("One moment…") }
        guard FreeSpace.has(FreeSpace.forPhoto, free: freeSpace) else { return show("Your iPhone is full. Free up some space first.", seconds: 3) }
        let settings = active, angle = self.angle, isFront = self.isFront, isSilent = self.isSilent
        var recipe = ShotRecipe(isVideo: false)
        let isOnSide = Self.quarterTurns(angle: Double(angle), isMirrored: false) % 2 != 0
        recipe.ratio = isOnSide ? 1 / settings.aspect.ratio : settings.aspect.ratio
        recipe.scale = frameScale
        recipe.look = CameraLook(settings, date: recipe.takenAt)
        savingCount += 1
        let plan = recipe, previous = thumbnail
        // iOS gives MyRoll a little time to finish when the user leaves right after the photo.
        let time = BackgroundTime("Save photo")
        Task {
            if isFront, settings.flash {
                isScreenFlashOn = true
                light.hold("flash")
                // The screen has to be bright, and the camera used to it, before the photo.
                try? await Task.sleep(for: .milliseconds(350))
            }
            blinkAndFly()
            let data: Data? = await withCheckedContinuation { continuation in
                session.takePhoto(flash: settings.flash && !isFront, isSilent: isSilent, angle: angle) { continuation.resume(returning: $0) }
            }
            endScreenFlash()
            if await !save(data, plan) {
                flying = nil
                thumbnail = previous
            }
            savingCount -= 1
            time.end()
            await readFreeSpace()
        }
    }

    /// False when the photo is lost. One that is still waiting is not lost.
    private func save(_ data: Data?, _ recipe: ShotRecipe) async -> Bool {
        guard let data else {
            show("Couldn’t take the photo. Try again.")
            return false
        }
        switch try? await CameraSaver.shared.savePhoto(data, recipe) {
        case .saved(let assetID):
            lastShotID = assetID
            show("Saved")
            return true
        case .waiting:
            show(Self.waitingText, seconds: 3)
            return true
        case .empty, nil:
            show("Couldn’t save the photo")
            return false
        }
    }

    private static let waitingText = "Not in Apple Photos yet. MyRoll kept it and will try again."

    /// The picture on screen flies into the corner while the real photo is finished.
    private func blinkAndFly() {
        shotCount += 1
        if let image = session.snapshot(ratio: settings.aspect.ratio) { flying = FlyingPicture(image: image) }
    }

    func landed(_ picture: FlyingPicture) {
        // A newer photo may already be flying, or this one failed.
        guard flying?.id == picture.id else { return }
        thumbnail = picture.image
        flying = nil
    }

    private func endScreenFlash() {
        isScreenFlashOn = false
        light.release("flash")
    }

    // MARK: Video

    private func startRecording() {
        guard FreeSpace.has(FreeSpace.forVideo, free: freeSpace) else { return show("Your iPhone is full. Free up some space first.", seconds: 3) }
        isStarting = true
        stopsWhenStarted = false
        let settings = active, scale = frameScale, fps = status?.fps ?? 30
        let turns = Self.quarterTurns(angle: Double(angle), isMirrored: isFront)
        let recipe = ShotRecipe(isVideo: true)
        Task {
            var hasSound: Bool?
            if let file = try? await CameraSaver.shared.beginVideo(recipe) {
                let plan = MoviePlan(
                    file: file, ratio: settings.aspect.ratio, scale: scale, quarterTurns: turns, fps: fps,
                    stamp: settings.dateStamp ? CameraLook.stampText(recipe.takenAt) : nil
                )
                playVideoSound(start: true)
                hasSound = await withCheckedContinuation { continuation in
                    session.startRecording(plan) { continuation.resume(returning: $0) }
                }
            }
            isStarting = false
            guard let hasSound else {
                _ = await CameraSaver.shared.finishVideo(recipe.id)
                show("Couldn’t start recording")
                return
            }
            video = recipe
            isRecording = true
            recordedSeconds = 0
            UIApplication.shared.isIdleTimerDisabled = true
            if isVideoLightOn { light.hold("video") }
            if !hasSound { show("Recording without sound") }
            // The camera went away while the video was starting.
            if stopsWhenStarted { stopRecording() } else { runClock() }
        }
    }

    private func runClock() {
        let start = ContinuousClock.now
        clockTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                let seconds = Int(start.duration(to: .now).components.seconds)
                guard seconds != recordedSeconds else { continue }
                recordedSeconds = seconds
                await readFreeSpace()
                guard !Task.isCancelled else { return }
                if !FreeSpace.has(FreeSpace.forVideo / 2, free: freeSpace) {
                    stopRecording(because: "Your iPhone is full. The video was saved.")
                    return
                }
                session.isRecordingWell { [weak self] isWell in
                    if !isWell { self?.stopRecording(because: "The recording stopped") }
                }
            }
        }
    }

    func stopRecording(because reason: String? = nil) {
        if isStarting { stopsWhenStarted = true }
        guard isRecording, let recipe = video else { return }
        isRecording = false
        video = nil
        clockTask?.cancel()
        light.release("video")
        UIApplication.shared.isIdleTimerDisabled = false
        playVideoSound(start: false)
        let picture = session.snapshot(ratio: settings.aspect.ratio)
        let time = BackgroundTime("Save video")
        savingCount += 1
        Task {
            let _: Bool = await withCheckedContinuation { continuation in
                session.stopRecording { continuation.resume(returning: $0) }
            }
            // A setting changed during the video may need another lens.
            if isOnScreen { apply() }
            switch await CameraSaver.shared.finishVideo(recipe.id) {
            case .saved(let assetID):
                lastShotID = assetID
                if let picture { thumbnail = picture }
                show(reason ?? "Saved", seconds: reason == nil ? 1.4 : 3)
            case .waiting: show(Self.waitingText, seconds: 3)
            case .empty: show("Couldn’t save the video")
            }
            savingCount -= 1
            time.end()
            await readFreeSpace()
        }
    }

    /// iOS makes the sound for photos by itself, but not for videos recorded this way.
    private func playVideoSound(start: Bool) {
        if !isSilent { AudioServicesPlaySystemSound(start ? 1117 : 1118) }
    }

    // MARK: Level

    private func followLevel() {
        guard isOnScreen, settings.level, motion.isAccelerometerAvailable else { return motion.stopAccelerometerUpdates() }
        guard !motion.isAccelerometerActive else { return }
        motion.accelerometerUpdateInterval = 1.0 / 15
        gravity = nil
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let now = data?.acceleration else { return }
            MainActor.assumeIsolated { self?.tilted(now) }
        }
    }

    private func tilted(_ now: CMAcceleration) {
        let old = gravity ?? now
        let next = CMAcceleration(x: old.x + (now.x - old.x) * 0.3, y: old.y + (now.y - old.y) * 0.3, z: old.z + (now.z - old.z) * 0.3)
        gravity = next
        let reading = LevelReading(x: next.x, y: next.y, z: next.z)
        if abs(reading.tilt - level.tilt) > 0.15 || reading.isFlat != level.isFlat { level = reading }
    }
}

/// Makes the screen as bright as it goes while anything holds it, then puts it back.
@MainActor
final class ScreenLight {
    private var holders: Set<String> = []
    private var before: CGFloat?

    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    func hold(_ key: String) {
        holders.insert(key)
        guard before == nil, let screen else { return }
        before = screen.brightness
        screen.brightness = 1
    }

    func release(_ key: String) {
        holders.remove(key)
        if holders.isEmpty { restore() }
    }

    func releaseAll() {
        holders.removeAll()
        restore()
    }

    private func restore() {
        guard let before else { return }
        screen?.brightness = before
        self.before = nil
    }
}

/// Asks iOS for a little more time when MyRoll goes to the background while saving.
@MainActor
final class BackgroundTime {
    private var task = UIBackgroundTaskIdentifier.invalid

    init(_ name: String) {
        task = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
