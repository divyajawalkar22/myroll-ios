import AVFoundation
import CoreImage
import UIKit

/// The iPhone's camera: starts it, switches lenses, takes photos and records video.
/// Camera changes run on `queue` and pictures arrive on `frameQueue`, so the screen never waits.
/// Android equivalent: the camera half of `CameraScreen.kt`, with `LookSurfaceProcessor.kt`.
final class CameraSession: NSObject, @unchecked Sendable {
    /// What the screen wants.
    struct Setup: Equatable, Sendable {
        var front = false
        var mode = CaptureMode.photo
        /// Video in 9:16 uses the camera's wide shape. All others use the taller 4:3.
        var wideVideo = false
        var fps60 = false
        /// Shutter speed or ISO set by hand. iOS allows that only on a single lens.
        var manual = false
    }

    /// What the running camera can do.
    struct Status: Equatable, Sendable {
        var front = false
        var canFlip = false
        var hasFlash = false
        var hasTorch = false
        var lenses = [CameraLens(kind: .wide, factor: 1)]
        var minimumZoom = 1.0
        var maximumZoom = 1.0
        var zoom = 1.0
        /// What the 1× lens equals on a full-frame camera, in millimeters.
        var baseFocal = 26.0
        /// Nil when nothing can be set by hand.
        var limits: ExposureLimits?
        /// The lens in use takes shutter speed and ISO.
        var isOneLens = false
        var canRecord60 = false
        var fps = 30
        var maximumBias = 0.0
        /// iOS lets MyRoll take photos without the shutter sound.
        var canBeSilent = false
    }

    enum Problem: Equatable, Sendable {
        case noCamera, inUse, splitScreen, tooHot, unavailable

        var message: String {
            switch self {
            case .noCamera: return "This iPhone doesn’t have a camera MyRoll can use"
            case .inUse: return "Another app is using the camera."
            case .splitScreen: return "The camera isn’t available while two apps share the screen."
            case .tooHot: return "Your iPhone is too hot for the camera. Let it cool down first."
            case .unavailable: return "The camera isn’t available right now."
            }
        }
    }

    enum Event: Sendable {
        case running(Status, AVCaptureDevice)
        /// The first picture after the camera started or changed.
        case firstPicture
        /// Nil once it is solved.
        case problem(Problem?)
        /// The camera stopped, so a recording has to end.
        case interrupted
        case warm
        case soundLost
    }

    /// Runs on the main thread. Set it before starting.
    var onEvent: (@MainActor (Event) -> Void)?

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.myroll.camera", qos: .userInitiated)
    private let frameQueue = DispatchQueue(label: "com.myroll.camera.frames", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let microphone = Microphone()

    // Only touched on `queue`.
    private var input: AVCaptureDeviceInput?
    private var setup = Setup()
    private var status = Status()
    /// iOS counts zoom from the widest lens of the camera in use. This turns what people see into that.
    private var zoomUnit = 1.0
    private var wantsRunning = false
    private var isRecording = false
    private var photos: [Int64: PhotoReceiver] = [:]
    private var wantsTorch = false
    private var bias = 0.0
    private var shutter = 0
    private var iso = 0
    private var autoExposure = (seconds: 1.0 / 60, iso: 400.0)
    private var focusCount = 0
    private var heat: NSKeyValueObservation?
    private var observers: [NSObjectProtocol] = []

    // Only touched on `frameQueue`.
    private var writer: MovieWriter?
    private var waitsForPicture = false
    private var tonePool: CVPixelBufferPool?
    private var tonePoolSize = CGSize.zero

    // Shared between threads, behind the lock.
    private let lock = NSLock()
    private var sharedLook = CameraLook()
    private var sharedFrame: CVPixelBuffer?
    private weak var sharedScreen: AVSampleBufferDisplayLayer?

    private func locked<Value>(_ work: () -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return work()
    }

    /// Temperature and tone for the viewfinder and a running video.
    var look: CameraLook {
        get { locked { sharedLook } }
        set { locked { sharedLook = newValue } }
    }

    /// Where the viewfinder is drawn.
    func show(on layer: AVSampleBufferDisplayLayer?) { locked { sharedScreen = layer } }

    private func send(_ event: Event) {
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated { onEvent?(event) }
        }
    }

    // MARK: Cameras

    private static let backTypes: [AVCaptureDevice.DeviceType] = [
        .builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera,
    ]
    private static let frontTypes: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .builtInTrueDepthCamera, .builtInUltraWideCamera]

    /// The best camera on that side. The types above are in order of preference.
    private static func camera(front: Bool) -> AVCaptureDevice? {
        let types = front ? frontTypes : backTypes
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: front ? .front : .back).devices
        return types.lazy.compactMap { type in found.first { $0.deviceType == type } }.first
    }

    /// False in the simulator.
    static let hasCamera = camera(front: false) != nil || camera(front: true) != nil

    private static func kind(_ device: AVCaptureDevice) -> CameraLens.Kind {
        switch device.deviceType {
        case .builtInUltraWideCamera: return .ultraWide
        case .builtInTelephotoCamera: return .telephoto
        default: return .wide
        }
    }

    // MARK: Starting and stopping

    func start(_ setup: Setup) {
        queue.async { [self] in
            wantsRunning = true
            observe()
            configure(setup)
        }
    }

    /// Changes the camera, unless a video is being recorded.
    func change(_ setup: Setup) {
        queue.async { [self] in
            guard wantsRunning, !isRecording, setup != self.setup || input == nil else { return }
            configure(setup)
        }
    }

    func stop() {
        queue.async { [self] in
            wantsRunning = false
            stopIfIdle()
        }
    }

    /// A photo that is still being taken is finished first.
    private func stopIfIdle() {
        guard !wantsRunning, photos.isEmpty, session.isRunning else { return }
        setTorch(false)
        session.stopRunning()
    }

    private func configure(_ next: Setup) {
        let zoom = next.front == setup.front && input != nil ? status.zoom : 1
        rememberAutoExposure()
        guard let main = Self.camera(front: next.front) ?? Self.camera(front: !next.front) else { return send(.problem(.noCamera)) }
        let isFront = main.position == .front

        // All lenses of the best camera, and the one that is used.
        let parts = main.isVirtualDevice ? main.constituentDevices : [main]
        let lenses = isFront ? [CameraLens(kind: .wide, factor: 1)]
            : CameraZoom.lenses(parts.map(Self.kind), switchOvers: main.virtualDeviceSwitchOverVideoZoomFactors.map(\.doubleValue))
        var device = main, unit = lenses.first?.factor ?? 1
        if next.manual, main.isVirtualDevice, let lens = CameraZoom.lens(for: zoom, in: lenses),
           let index = lenses.firstIndex(of: lens), parts.indices.contains(index) {
            device = parts[index]
            unit = lens.factor
        }

        session.beginConfiguration()
        guard use(device) else {
            session.commitConfiguration()
            return send(.problem(.unavailable))
        }
        let fps = chooseFormat(device, next)
        connect(isFront)
        session.commitConfiguration()

        if let largest = Self.photoSize(device.activeFormat.supportedMaxPhotoDimensions) { photoOutput.maxPhotoDimensions = largest }
        setup = next
        zoomUnit = unit
        let limits = Self.limits(parts.first { Self.kind($0) == .wide } ?? device)
        status = Status(
            front: isFront,
            canFlip: Self.camera(front: !isFront) != nil,
            hasFlash: device.hasFlash && photoOutput.supportedFlashModes.contains(.on),
            hasTorch: device.hasTorch && device.isTorchModeSupported(.on),
            lenses: lenses,
            minimumZoom: lenses.first?.factor ?? 1,
            maximumZoom: CameraZoom.maximum(lenses, device: Double(main.maxAvailableVideoZoomFactor) * (lenses.first?.factor ?? 1)),
            zoom: zoom,
            baseFocal: min(max((CameraZoom.equivalentFocal(fieldOfView: Double(device.activeFormat.videoFieldOfView)) ?? 26 * unit) / unit, 8), 60),
            limits: limits,
            isOneLens: device.isExposureModeSupported(.custom),
            canRecord60: Self.videoFormat(device, wide: next.wideVideo, fps: 60) != nil,
            fps: fps,
            maximumBias: min(Double(device.maxExposureTargetBias), 2),
            canBeSilent: canBeSilent
        )
        applyZoom(zoom)
        applyExposure()
        watchHeat(device)
        frameQueue.async { self.waitsForPicture = true }
        if !session.isRunning { session.startRunning() }
        setTorch(wantsTorch)
        send(.running(status, device))
        if session.isRunning { send(.problem(nil)) }
    }

    private var canBeSilent: Bool {
        if #available(iOS 18.0, *) { return photoOutput.isShutterSoundSuppressionSupported }
        return false
    }

    /// Puts this camera in the session.
    private func use(_ device: AVCaptureDevice) -> Bool {
        if input?.device.uniqueID != device.uniqueID {
            guard let next = try? AVCaptureDeviceInput(device: device) else { return false }
            let previous = input
            if let previous { session.removeInput(previous) }
            // A format chosen for the previous camera must not be asked of this one.
            session.sessionPreset = .inputPriority
            guard session.canAddInput(next) else {
                if let previous, session.canAddInput(previous) { session.addInput(previous) }
                return false
            }
            session.addInput(next)
            input = next
        }
        if session.outputs.isEmpty {
            guard session.canAddOutput(photoOutput), session.canAddOutput(videoOutput) else { return false }
            session.addOutput(photoOutput)
            session.addOutput(videoOutput)
            photoOutput.maxPhotoQualityPrioritization = .balanced
            videoOutput.alwaysDiscardsLateVideoFrames = true
            let format = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            if videoOutput.availableVideoPixelFormatTypes.contains(format) {
                videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: Int(format)]
            }
            videoOutput.setSampleBufferDelegate(self, queue: frameQueue)
        }
        return true
    }

    /// Photos use the whole sensor. Videos use the shape and speed that were asked for. Returns the video speed.
    private func chooseFormat(_ device: AVCaptureDevice, _ setup: Setup) -> Int {
        guard setup.mode == .video else {
            session.automaticallyConfiguresCaptureDeviceForWideColor = true
            if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
            return 30
        }
        // Ordinary colors, because every phone and app can show them in a video.
        session.automaticallyConfiguresCaptureDeviceForWideColor = false
        let fast = setup.fps60 ? Self.videoFormat(device, wide: setup.wideVideo, fps: 60) : nil
        let format = fast ?? Self.videoFormat(device, wide: setup.wideVideo, fps: 30) ?? Self.videoFormat(device, wide: true, fps: 30)
        guard let format, (try? device.lockForConfiguration()) != nil else {
            if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
            return 30
        }
        defer { device.unlockForConfiguration() }
        let fps = fast != nil ? 60 : 30
        session.sessionPreset = .inputPriority
        device.activeFormat = format
        if format.supportedColorSpaces.contains(.sRGB) { device.activeColorSpace = .sRGB }
        let frame = CMTime(value: 1, timescale: CMTimeScale(fps))
        device.activeVideoMinFrameDuration = frame
        device.activeVideoMaxFrameDuration = frame
        return fps
    }

    private static func videoFormat(_ device: AVCaptureDevice, wide: Bool, fps: Double) -> AVCaptureDevice.Format? {
        let ordinary = [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        let formats = device.formats.filter { ordinary.contains(CMFormatDescriptionGetMediaSubType($0.formatDescription)) }
        let choices = formats.map { format -> VideoFormat in
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return VideoFormat(
                width: Int(size.width), height: Int(size.height),
                fastest: format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0,
                fieldOfView: Double(format.videoFieldOfView)
            )
        }
        return VideoFormat.best(in: choices, wide: wide, fps: fps).map { formats[$0] }
    }

    /// Up to 24 megapixels. Larger ones are slow to take and to finish.
    private static func photoSize(_ sizes: [CMVideoDimensions]) -> CMVideoDimensions? {
        func pixels(_ size: CMVideoDimensions) -> Int { Int(size.width) * Int(size.height) }
        return sizes.filter { pixels($0) <= 26_000_000 }.max { pixels($0) < pixels($1) } ?? sizes.first
    }

    private static func limits(_ device: AVCaptureDevice) -> ExposureLimits? {
        guard device.isExposureModeSupported(.custom) else { return nil }
        let format = device.activeFormat
        return ExposureLimits(
            shortest: format.minExposureDuration.seconds, longest: format.maxExposureDuration.seconds,
            lowestISO: Double(format.minISO), highestISO: Double(format.maxISO)
        )
    }

    /// Upright pictures, and selfies like a mirror.
    private func connect(_ isFront: Bool) {
        for output in [photoOutput, videoOutput] as [AVCaptureOutput] {
            guard let connection = output.connection(with: .video) else { continue }
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = isFront
            }
        }
    }

    private func change(_ device: AVCaptureDevice, _ work: (AVCaptureDevice) -> Void) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        work(device)
        device.unlockForConfiguration()
    }

    // MARK: Zoom, focus and exposure

    /// `zoom` is what people see: 1 is the main lens.
    func setZoom(_ zoom: Double) {
        queue.async { [self] in
            guard input != nil else { return }
            let wanted = min(max(zoom, status.minimumZoom), status.maximumZoom)
            // By hand, only one lens works at a time, so another lens means another camera.
            if setup.manual, status.lenses.count > 1, !isRecording,
               CameraZoom.lens(for: wanted, in: status.lenses)?.factor != zoomUnit {
                status.zoom = wanted
                configure(setup)
            } else {
                applyZoom(wanted)
            }
        }
    }

    private func applyZoom(_ zoom: Double) {
        guard let device = input?.device else { return }
        let factor = min(max(zoom / zoomUnit, Double(device.minAvailableVideoZoomFactor)), Double(device.maxAvailableVideoZoomFactor))
        change(device) { $0.videoZoomFactor = CGFloat(factor) }
        status.zoom = factor * zoomUnit
    }

    /// `point` is a share of the viewfinder, whose shape is `ratio`. After four seconds the camera decides again.
    func focus(at point: CGPoint, ratio: Double) {
        queue.async { [self] in
            guard let device = input?.device, let frame = locked({ sharedFrame }) else { return }
            let width = Double(CVPixelBufferGetWidth(frame)), height = Double(CVPixelBufferGetHeight(frame))
            let region = SavedRegion(frameWidth: width, frameHeight: height, ratio: ratio)
            let x = (region.left + Double(point.x) * region.width) * width, y = (region.top + Double(point.y) * region.height) * height
            let place = videoOutput.metadataOutputRectConverted(fromOutputRect: CGRect(x: x, y: y, width: 1, height: 1))
            focus(device, at: CGPoint(x: min(max(place.midX, 0), 1), y: min(max(place.midY, 0), 1)), once: true)
            focusCount += 1
            let count = focusCount
            queue.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard let self, self.focusCount == count, let device = self.input?.device else { return }
                self.focus(device, at: CGPoint(x: 0.5, y: 0.5), once: false)
            }
        }
    }

    private func focus(_ device: AVCaptureDevice, at point: CGPoint, once: Bool) {
        change(device) { device in
            if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = point }
            let focus: AVCaptureDevice.FocusMode = once ? .autoFocus : .continuousAutoFocus
            if device.isFocusModeSupported(focus) { device.focusMode = focus }
            guard device.exposureMode != .custom else { return }
            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = point }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        }
    }

    /// Brighter or darker than the camera would choose.
    func setBias(_ value: Double) {
        queue.async { [self] in
            bias = value
            applyExposure()
        }
    }

    /// Shutter speed as 1/x of a second, and ISO. Zero is automatic.
    func setManual(shutter: Int, iso: Int) {
        queue.async { [self] in
            rememberAutoExposure()
            self.shutter = shutter
            self.iso = iso
            applyExposure()
        }
    }

    private func rememberAutoExposure() {
        guard let device = input?.device, session.isRunning, device.exposureMode != .custom, device.exposureDuration.seconds > 0 else { return }
        autoExposure = (device.exposureDuration.seconds, Double(device.iso))
    }

    private func applyExposure() {
        guard let device = input?.device else { return }
        var manual: ManualExposure?
        if let limits = Self.limits(device) {
            manual = .make(shutter: shutter, iso: iso, autoSeconds: autoExposure.seconds, autoISO: autoExposure.iso, limits: limits)
        }
        let bias = Float(self.bias)
        change(device) { device in
            if let manual {
                let format = device.activeFormat
                // iOS closes the app for values that are even slightly outside the limits.
                let duration = CMTimeClampToRange(
                    CMTime(seconds: manual.seconds, preferredTimescale: 1_000_000_000),
                    range: CMTimeRange(start: format.minExposureDuration, end: format.maxExposureDuration)
                )
                device.setExposureModeCustom(duration: duration, iso: min(max(Float(manual.iso), format.minISO), format.maxISO))
            } else {
                if device.exposureMode == .custom, device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.setExposureTargetBias(min(max(bias, device.minExposureTargetBias), device.maxExposureTargetBias))
            }
        }
    }

    /// A steady light for videos.
    func setLight(_ isOn: Bool) {
        queue.async { [self] in
            wantsTorch = isOn
            setTorch(isOn)
        }
    }

    private func setTorch(_ isOn: Bool) {
        guard let device = input?.device, device.hasTorch else { return }
        let mode: AVCaptureDevice.TorchMode = isOn && device.isTorchAvailable ? .on : .off
        guard device.torchMode != mode, device.isTorchModeSupported(mode) else { return }
        change(device) { $0.torchMode = mode }
    }

    // MARK: Photos

    /// Takes a photo. `angle` is how the iPhone is held. `done` gets the photo file, or nil when it failed.
    func takePhoto(flash: Bool, isSilent: Bool, angle: CGFloat, _ done: @escaping @Sendable (Data?) -> Void) {
        queue.async { [self] in
            guard session.isRunning, let connection = photoOutput.connection(with: .video), connection.isEnabled, connection.isActive else {
                return done(nil)
            }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
            let settings = photoOutput.availablePhotoCodecTypes.contains(.hevc)
                ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc]) : AVCapturePhotoSettings()
            settings.maxPhotoDimensions = photoOutput.maxPhotoDimensions
            // Combining several pictures would change a shutter speed chosen by hand.
            settings.photoQualityPrioritization = input?.device.exposureMode == .custom ? .speed : .balanced
            settings.flashMode = flash && photoOutput.supportedFlashModes.contains(.on) ? .on : .off
            if #available(iOS 18.0, *), photoOutput.isShutterSoundSuppressionSupported {
                settings.isShutterSoundSuppressionEnabled = isSilent
            }
            let id = settings.uniqueID
            let receiver = PhotoReceiver { [self] data in
                done(data)
                queue.async { [self] in
                    photos[id] = nil
                    stopIfIdle()
                }
            }
            photos[id] = receiver
            photoOutput.capturePhoto(with: settings, delegate: receiver)
        }
    }

    // MARK: Video

    /// Starts a video. `done` says whether it has sound, or gets nil when it couldn't start.
    func startRecording(_ plan: MoviePlan, _ done: @escaping @Sendable (Bool?) -> Void) {
        queue.async { [self] in
            guard session.isRunning, !isRecording else { return done(nil) }
            isRecording = true
            let onEnd: @Sendable () -> Void = { [weak self] in
                self?.frameQueue.async {
                    guard let self, let writer = self.writer, writer.hasSound else { return }
                    writer.endSound()
                    self.send(.soundLost)
                }
            }
            microphone.start(self, on: frameQueue, onEnd: onEnd) { [self] settings in
                frameQueue.async { [self] in
                    let frame = locked { sharedFrame }
                    let size = frame.map { CGSize(width: CVPixelBufferGetWidth($0), height: CVPixelBufferGetHeight($0)) }
                    writer = size.flatMap { try? MovieWriter(plan, frame: $0, soundSettings: settings) }
                    guard let writer else {
                        endRecording()
                        return done(nil)
                    }
                    done(writer.hasSound)
                }
            }
        }
    }

    /// Ends the video. `done` gets false when nothing was recorded.
    func stopRecording(_ done: @escaping @Sendable (Bool) -> Void) {
        frameQueue.async { [self] in
            let finished = writer
            writer = nil
            endRecording()
            if let finished { finished.finish(done) } else { done(false) }
        }
    }

    private func endRecording() {
        microphone.stop()
        queue.async { self.isRecording = false }
    }

    /// The file can still be written.
    func isRecordingWell(_ answer: @escaping @MainActor (Bool) -> Void) {
        frameQueue.async { [self] in
            let isWell = writer?.isWorking ?? true
            DispatchQueue.main.async { MainActor.assumeIsolated { answer(isWell) } }
        }
    }

    // MARK: The viewfinder's picture

    /// The picture on screen, small, for the corner and while the camera changes.
    func snapshot(ratio: Double) -> UIImage? {
        guard let frame = locked({ sharedFrame }) else { return nil }
        let cut = CameraRenderer.crop(CIImage(cvPixelBuffer: frame), ratio: ratio, scale: 1)
        let share = min(1, 360 / cut.extent.width)
        let size = CGSize(width: (cut.extent.width * share).rounded(), height: max((cut.extent.height * share).rounded(), 1))
        let image = CameraRenderer.tone(CameraRenderer.resized(cut, to: size), look)
        return CameraRenderer.context.createCGImage(image, from: image.extent).map { UIImage(cgImage: $0) }
    }

    private func display(_ buffer: CMSampleBuffer, _ frame: CVPixelBuffer, _ look: CameraLook) {
        guard let layer = locked({ sharedScreen }) else { return }
        let screen = layer.sampleBufferRenderer
        if screen.status == .failed || screen.requiresFlushToResumeDecoding { screen.flush() }
        guard let picture = look.hasTone ? toned(buffer, frame, look) : buffer else { return }
        if let notes = CMSampleBufferGetSampleAttachmentsArray(picture, createIfNecessary: true), CFArrayGetCount(notes) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(notes, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        screen.enqueue(picture)
    }

    /// A copy of the camera's picture with temperature and tone.
    private func toned(_ buffer: CMSampleBuffer, _ frame: CVPixelBuffer, _ look: CameraLook) -> CMSampleBuffer? {
        let size = CGSize(width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame))
        if tonePool == nil || tonePoolSize != size {
            let details: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ]
            tonePool = nil
            CVPixelBufferPoolCreate(nil, nil, details as CFDictionary, &tonePool)
            tonePoolSize = size
        }
        var made: CVPixelBuffer?
        guard let tonePool, CVPixelBufferPoolCreatePixelBuffer(nil, tonePool, &made) == kCVReturnSuccess, let output = made else { return nil }
        // The numbers mean the same colors as in the camera's own picture.
        for key in [kCVImageBufferColorPrimariesKey, kCVImageBufferTransferFunctionKey] {
            if let value = CVBufferCopyAttachment(frame, key, nil) { CVBufferSetAttachment(output, key, value, .shouldPropagate) }
        }
        let image = CameraRenderer.tone(CIImage(cvPixelBuffer: frame), look)
        CameraRenderer.context.render(image, to: output, bounds: image.extent, colorSpace: nil)
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: output, formatDescriptionOut: &format)
        guard let format else { return nil }
        var timing = CMSampleTimingInfo(
            duration: CMSampleBufferGetDuration(buffer), presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(buffer), decodeTimeStamp: .invalid
        )
        var result: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: output, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &result
        )
        return result
    }

    // MARK: Interruptions

    private func observe() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] note in
                let reason = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int).flatMap(AVCaptureSession.InterruptionReason.init(rawValue:))
                self?.send(.interrupted)
                switch reason {
                case .videoDeviceNotAvailableInBackground: break
                case .videoDeviceInUseByAnotherClient, .audioDeviceInUseByAnotherClient: self?.send(.problem(.inUse))
                case .videoDeviceNotAvailableWithMultipleForegroundApps: self?.send(.problem(.splitScreen))
                case .videoDeviceNotAvailableDueToSystemPressure: self?.send(.problem(.tooHot))
                default: self?.send(.problem(.unavailable))
                }
            },
            center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in
                self?.send(.problem(nil))
            },
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] note in
                guard let self else { return }
                self.send(.interrupted)
                let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
                self.queue.async {
                    // iOS restarted its camera service, so the camera only has to be started again.
                    if error?.code == .mediaServicesWereReset, self.wantsRunning { self.session.startRunning() }
                    if !self.session.isRunning, self.wantsRunning { self.send(.problem(.unavailable)) }
                }
            },
        ]
    }

    private func watchHeat(_ device: AVCaptureDevice) {
        heat = device.observe(\.systemPressureState, options: [.new]) { [weak self] device, _ in
            guard let self else { return }
            switch device.systemPressureState.level {
            case .serious: self.send(.warm)
            // Ends a video while it can still be saved. iOS stops the camera next.
            case .critical, .shutdown:
                self.send(.interrupted)
                self.send(.warm)
            default: break
            }
        }
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }
}

// MARK: - Pictures and sound from the camera

extension CameraSession: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard output === videoOutput else {
            if let sound = onCameraTime(sampleBuffer) { writer?.append(sound: sound) }
            return
        }
        guard let frame = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let look = locked {
            sharedFrame = frame
            return sharedLook
        }
        display(sampleBuffer, frame, look)
        writer?.append(frame, look: look, at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        if waitsForPicture {
            waitsForPicture = false
            send(.firstPicture)
        }
    }

    /// The microphone has its own clock. This keeps sound and picture together.
    private func onCameraTime(_ buffer: CMSampleBuffer) -> CMSampleBuffer? {
        let time = CMSampleBufferGetPresentationTimeStamp(buffer)
        let shift = CMTimeSubtract(microphone.time(time, on: session.synchronizationClock), time)
        guard abs(shift.seconds) > 0.0005 else { return buffer }
        var timing = CMSampleTimingInfo()
        guard CMSampleBufferGetSampleTimingInfo(buffer, at: 0, timingInfoOut: &timing) == noErr else { return buffer }
        timing.presentationTimeStamp = CMTimeAdd(timing.presentationTimeStamp, shift)
        timing.decodeTimeStamp = .invalid
        var result: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(
            allocator: nil, sampleBuffer: buffer, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &result
        )
        return result
    }
}

/// Receives one photo.
private final class PhotoReceiver: NSObject, AVCapturePhotoCaptureDelegate {
    private let done: @Sendable (Data?) -> Void
    private var data: Data?

    init(_ done: @escaping @Sendable (Data?) -> Void) { self.done = done }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if error == nil { data = photo.fileDataRepresentation() }
    }

    /// Always the last call for a photo, also when it failed.
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        done(data)
    }
}
