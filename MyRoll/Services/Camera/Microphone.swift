import AVFoundation

/// The microphone, on only while a video is recorded. It has its own session, so switching it on
/// doesn't make the picture stutter, and a call takes away only the sound.
final class Microphone: NSObject, @unchecked Sendable {
    static var isAllowed: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }

    private let session = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    private let queue = DispatchQueue(label: "com.myroll.microphone")
    private var observers: [NSObjectProtocol] = []
    private var onEnd: (@Sendable () -> Void)?

    /// Starts listening. `ready` gets the settings for the video file, or nil when there is no sound.
    /// `onEnd` runs when something else takes the microphone.
    func start(
        _ delegate: AVCaptureAudioDataOutputSampleBufferDelegate, on delegateQueue: DispatchQueue,
        onEnd: @escaping @Sendable () -> Void, ready: @escaping @Sendable ([String: Any]?) -> Void
    ) {
        queue.async { [self] in
            guard Self.isAllowed, prepare() else { return ready(nil) }
            self.onEnd = onEnd
            output.setSampleBufferDelegate(delegate, queue: delegateQueue)
            session.startRunning()
            guard session.isRunning, let settings = output.recommendedAudioSettingsForAssetWriter(writingTo: .mov) else {
                session.stopRunning()
                return ready(nil)
            }
            ready(settings)
        }
    }

    func stop() {
        queue.async { [self] in
            onEnd = nil
            output.setSampleBufferDelegate(nil, queue: nil)
            guard session.isRunning else { return }
            session.stopRunning()
            // Music that was playing may continue.
            StageAudio.release()
        }
    }

    /// The same moment on the camera's clock.
    func time(_ time: CMTime, on clock: CMClock?) -> CMTime {
        guard let own = session.synchronizationClock, let clock else { return time }
        return CMSyncConvertTime(time, from: own, to: clock)
    }

    private func prepare() -> Bool {
        guard session.inputs.isEmpty else { return true }
        guard let device = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(output) else { return false }
        session.addInput(input)
        session.addOutput(output)
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                self.queue.async { self.onEnd?() }
            })
        }
        return true
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }
}
