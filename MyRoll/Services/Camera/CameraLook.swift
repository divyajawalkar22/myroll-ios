import CoreImage
import UIKit

/// MyRoll's look: temperature, tone and the date stamp. Same formulas as Android's `whiteBalanceGains` and `LookGl.kt`.
struct CameraLook: Codable, Equatable, Sendable {
    /// -100 (cool) to 100 (warm).
    var temperature = 0
    /// -50 (green) to 50 (magenta).
    var tint = 0
    /// The date to print, or nil for none.
    var stamp: String?

    var hasTone: Bool { temperature != 0 || tint != 0 }
    var isPlain: Bool { !hasTone && stamp == nil }

    init(temperature: Int = 0, tint: Int = 0, stamp: String? = nil) {
        self.temperature = temperature
        self.tint = tint
        self.stamp = stamp
    }

    init(_ settings: CameraSettings, date: Date = Date()) {
        self.init(temperature: settings.temperature, tint: settings.tint, stamp: settings.dateStamp ? Self.stampText(date) : nil)
    }

    /// How much red, green and blue are multiplied by.
    var gains: [Double] {
        let t = Double(min(max(temperature, -100), 100)) / 100, m = Double(min(max(tint, -50), 50)) / 50
        return [(1 + 0.26 * t) * (1 + 0.05 * m), 1 - 0.16 * m, (1 - 0.26 * t) * (1 + 0.05 * m)]
    }

    /// The Kelvin shown: 2500 (cool), 5600 (neutral), 9500 (warm).
    static func kelvin(_ temperature: Int) -> Int {
        let t = Double(min(max(temperature, -100), 100)) / 100
        return Int(((5600 + (t >= 0 ? 3900 : 3100) * t) / 100).rounded()) * 100
    }

    /// The date the way an old digital camera printed it: ’YY MM DD.
    static func stampText(_ date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "’%02d %02d %02d", (parts.year ?? 0) % 100, parts.month ?? 0, parts.day ?? 0)
    }
}

/// The orange date as a picture.
enum DateStamp {
    /// Text height and distance from the corner, as shares of the picture's short side.
    static let textShare = 0.045
    static let marginShare = 0.045

    /// `textSize` is in pixels, and so is the picture.
    static func image(_ text: String, textSize: Double) -> UIImage {
        let size = CGFloat(max(textSize, 8))
        let glow = NSShadow()
        glow.shadowColor = UIColor(red: 1, green: 0x7A / 255, blue: 0x1E / 255, alpha: 0.8)
        glow.shadowBlurRadius = size * 0.16
        glow.shadowOffset = .zero
        let line = NSAttributedString(string: text, attributes: [
            .font: UIFont.monospacedSystemFont(ofSize: size, weight: .bold),
            .foregroundColor: UIColor(red: 1, green: 0x8A / 255, blue: 0x2A / 255, alpha: 1),
            .kern: size * 0.06,
            .shadow: glow,
        ])
        let pad = (size * 0.3).rounded(), bounds = line.size()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let canvas = CGSize(width: ceil(bounds.width + pad * 2), height: ceil(bounds.height + pad * 2))
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in line.draw(at: CGPoint(x: pad, y: pad)) }
    }

    /// Where the stamp sits in a picture, measured from the bottom right corner.
    static func margin(in picture: CGSize) -> CGFloat { min(picture.width, picture.height) * CGFloat(marginShare) }
}

/// Puts the look on camera pictures. The viewfinder, photos and videos all use this, so they match.
enum CameraRenderer {
    /// Works on the picture's own numbers, like Android, instead of converting colors first.
    static let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])

    static func tone(_ image: CIImage, _ look: CameraLook) -> CIImage {
        guard look.hasTone else { return image }
        let gains = look.gains
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: gains[0], y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: gains[1], z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: gains[2], w: 0),
        ]).applyingFilter("CIColorClamp", parameters: [
            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0), "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1),
        ])
    }

    /// Cuts out what is saved and moves it to zero.
    static func crop(_ upright: CIImage, ratio: Double, scale: Double) -> CIImage {
        let whole = upright.extent
        let region = SavedRegion(frameWidth: whole.width, frameHeight: whole.height, ratio: ratio, scale: scale).pixels(in: whole.size)
            .offsetBy(dx: whole.minX, dy: whole.minY)
        return toZero(upright.cropped(to: region))
    }

    /// Turns a picture clockwise in quarter turns.
    static func turned(_ image: CIImage, quarterTurns: Int) -> CIImage {
        switch ((quarterTurns % 4) + 4) % 4 {
        case 1: return toZero(image.oriented(.right))
        case 2: return toZero(image.oriented(.down))
        case 3: return toZero(image.oriented(.left))
        default: return image
        }
    }

    static func resized(_ image: CIImage, to size: CGSize) -> CIImage {
        guard image.extent.size != size else { return image }
        // Stretching the edge pixels outward keeps the new edges sharp.
        return image.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: size.width / image.extent.width, y: size.height / image.extent.height))
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    /// The stamp for a picture of this size, already in place.
    static func stamp(_ text: String, in size: CGSize) -> CIImage? {
        let drawn = DateStamp.image(text, textSize: Double(min(size.width, size.height)) * DateStamp.textShare)
        guard let picture = drawn.cgImage else { return nil }
        let margin = DateStamp.margin(in: size)
        // Core Image measures from the bottom left.
        return CIImage(cgImage: picture).transformed(by: CGAffineTransform(
            translationX: (size.width - margin - CGFloat(picture.width)).rounded(), y: margin.rounded()
        ))
    }

    static func add(_ stamp: CIImage?, to image: CIImage) -> CIImage {
        guard let stamp else { return image }
        return stamp.composited(over: image).cropped(to: image.extent)
    }

    private static func toZero(_ image: CIImage) -> CIImage {
        image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    }
}
