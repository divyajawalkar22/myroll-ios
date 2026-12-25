import AVFoundation
import CoreImage

/// What a recording looks like. It stays the same from start to end.
struct MoviePlan: Sendable {
    let file: URL
    let ratio: Double
    let scale: Double
    /// Clockwise turns that make a video taken sideways upright.
    let quarterTurns: Int
    let fps: Int
    let stamp: String?
}

/// Writes one video. Every call must come from the same queue. Android equivalent: `MovieRecorder`.
final class MovieWriter {
    private let writer: AVAssetWriter
    private let picture: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var sound: AVAssetWriterInput?
    private let plan: MoviePlan
    /// Before turning.
    private let drawnSize: CGSize
    private let stamp: CIImage?
    private var firstTime: CMTime?
    private var lastTime = CMTime.invalid

    /// `frame` is the size of the camera's upright pictures. `soundSettings` is nil for a silent video.
    init(_ plan: MoviePlan, frame: CGSize, soundSettings: [String: Any]?) throws {
        self.plan = plan
        let region = SavedRegion(frameWidth: frame.width, frameHeight: frame.height, ratio: plan.ratio, scale: plan.scale).pixels(in: frame)
        drawnSize = VideoSize.make(for: region.size)
        let isOnSide = plan.quarterTurns % 2 != 0
        let size = isOnSide ? CGSize(width: drawnSize.height, height: drawnSize.width) : drawnSize
        stamp = plan.stamp.flatMap { CameraRenderer.stamp($0, in: size) }

        writer = try AVAssetWriter(outputURL: plan.file, fileType: .mov)
        // Saves a playable part every few seconds, so a crash or an empty battery doesn't lose the whole video.
        writer.movieFragmentInterval = CMTime(seconds: 5, preferredTimescale: 600)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: VideoSize.bitRate(for: size, fps: plan.fps),
                AVVideoExpectedSourceFrameRateKey: plan.fps,
                AVVideoMaxKeyFrameIntervalDurationKey: 1,
            ],
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else { throw ShotError.notSaved }
        picture = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        picture.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: picture, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        guard writer.canAdd(picture) else { throw ShotError.notSaved }
        writer.add(picture)
        if let soundSettings, writer.canApply(outputSettings: soundSettings, forMediaType: .audio) {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: soundSettings)
            input.expectsMediaDataInRealTime = true
            if writer.canAdd(input) {
                writer.add(input)
                sound = input
            }
        }
        guard writer.startWriting() else { throw writer.error ?? ShotError.notSaved }
    }

    var hasSound: Bool { sound != nil }
    /// False once the file can't be written any more, for example when the iPhone is full.
    var isWorking: Bool { writer.status == .writing }

    /// `frame` is an upright picture from the camera.
    func append(_ frame: CVPixelBuffer, look: CameraLook, at time: CMTime) {
        guard isWorking, picture.isReadyForMoreMediaData, !lastTime.isValid || time > lastTime,
              let pool = adaptor.pixelBufferPool else { return }
        var made: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let output = made else { return }
        let cut = CameraRenderer.crop(CIImage(cvPixelBuffer: frame), ratio: plan.ratio, scale: plan.scale)
        let drawn = CameraRenderer.turned(CameraRenderer.resized(CameraRenderer.tone(cut, look), to: drawnSize), quarterTurns: plan.quarterTurns)
        let image = CameraRenderer.add(stamp, to: drawn)
        Self.mark709(output)
        CameraRenderer.context.render(image, to: output, bounds: image.extent, colorSpace: nil)
        if firstTime == nil {
            writer.startSession(atSourceTime: time)
            firstTime = time
        }
        if adaptor.append(output, withPresentationTime: time) { lastTime = time }
    }

    func append(sound buffer: CMSampleBuffer) {
        guard isWorking, let sound, let firstTime, sound.isReadyForMoreMediaData,
              CMSampleBufferGetPresentationTimeStamp(buffer) >= firstTime else { return }
        sound.append(buffer)
    }

    /// The microphone is gone, for example because of a call. The picture continues.
    func endSound() {
        sound?.markAsFinished()
        sound = nil
    }

    /// Closes the file. `done` gets false when there is nothing usable in it.
    func finish(_ done: @escaping @Sendable (Bool) -> Void) {
        guard isWorking, lastTime.isValid else {
            if writer.status == .writing { writer.cancelWriting() }
            // What was written before a failure may still play, and the saver checks that.
            done(lastTime.isValid)
            return
        }
        picture.markAsFinished()
        endSound()
        // Holding on to this object keeps the file open until iOS has closed it.
        writer.finishWriting { withExtendedLifetime(self) { done(true) } }
    }

    private static func mark709(_ buffer: CVPixelBuffer) {
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
    }
}
