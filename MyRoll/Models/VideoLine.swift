import CoreGraphics
import Foundation

/// Numbers behind the thin line under a playing video. Android equivalent: `VideoSeekBar`.
enum VideoLine {
    /// Space on each side of the line.
    static let inset: CGFloat = 20
    /// Tall on purpose: a drag that misses the line would swipe the video to Trash.
    static let touchHeight: CGFloat = 48

    /// Where `x` falls along the line, from 0 to 1.
    static func fraction(x: CGFloat, width: CGFloat) -> Double {
        let line = width - inset * 2
        return line <= 0 ? 0 : Double(min(1, max(0, (x - inset) / line)))
    }

    /// Seconds between preview pictures: close together in short clips, about 120 in a long one.
    static func previewStep(duration: Double) -> Double { max(0.2, duration / 120) }

    /// Seconds between updates: about one pixel of the line each time.
    static func tick(duration: Double) -> Double { min(0.25, max(1.0 / 60, duration / 1000)) }

    /// The preview keeps the shape of the video, inside a 176 pt box.
    static func previewSize(of video: CGSize) -> CGSize {
        let aspect = video.width > 0 && video.height > 0 ? video.width / video.height : 9.0 / 16
        let shape = min(2.2, max(0.45, aspect))
        return shape >= 1 ? CGSize(width: 176, height: 176 / shape) : CGSize(width: 176 * shape, height: 176)
    }

    /// Left edge of the preview: centered above the finger, but always on screen.
    static func previewX(fraction: Double, previewWidth: CGFloat, width: CGFloat) -> CGFloat {
        let center = inset + CGFloat(fraction) * (width - inset * 2)
        return max(12, min(width - previewWidth - 12, center - previewWidth / 2))
    }
}
