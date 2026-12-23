import Foundation

/// A crop from 0 to 1 over the rotated photo, measured from its top left corner.
struct CropBox: Equatable, Sendable {
    var left: Double
    var top: Double
    var right: Double
    var bottom: Double

    static let full = CropBox(left: 0, top: 0, right: 1, bottom: 1)

    var width: Double { right - left }
    var height: Double { bottom - top }
    var isFull: Bool { left <= 0.001 && top <= 0.001 && right >= 0.999 && bottom >= 0.999 }
    /// Smaller than a finger can have meant.
    var isTooSmall: Bool { width < 0.04 || height < 0.04 }

    var rotatedClockwise: CropBox { CropBox(left: 1 - bottom, top: left, right: 1 - top, bottom: right) }
    var mirrored: CropBox { CropBox(left: 1 - right, top: top, right: 1 - left, bottom: bottom) }

    init(left: Double, top: Double, right: Double, bottom: Double) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    private init(from a: CGPoint, to b: CGPoint) {
        self.init(left: min(a.x, b.x), top: min(a.y, b.y), right: max(a.x, b.x), bottom: max(a.y, b.y))
    }

    /// The largest centered crop of this shape. `ratio` is relative to the photo's own shape.
    static func centered(ratio: Double) -> CropBox {
        let width = min(ratio, 1), height = min(1 / ratio, 1)
        return CropBox(left: (1 - width) / 2, top: (1 - height) / 2, right: (1 + width) / 2, bottom: (1 + height) / 2)
    }

    /// Pulled from a fixed corner to a finger, keeping the shape and staying inside the photo.
    static func from(_ anchor: CGPoint, to point: CGPoint, ratio: Double?) -> CropBox {
        guard let ratio else { return CropBox(from: anchor, to: point) }
        let x = Double(anchor.x), y = Double(anchor.y)
        let dx = Double(point.x) - x, dy = Double(point.y) - y
        let maxWidth = dx >= 0 ? 1 - x : x
        let maxHeight = dy >= 0 ? 1 - y : y
        let wanted = max(abs(dx) / ratio, abs(dy))
        let height = max(min(wanted, min(maxWidth / ratio, maxHeight)), 0)
        let endX = x + (dx >= 0 ? height * ratio : -height * ratio)
        let endY = y + (dy >= 0 ? height : -height)
        return CropBox(from: anchor, to: CGPoint(x: endX, y: endY))
    }

    func moved(by delta: CGPoint) -> CropBox {
        let newLeft = min(max(left + Double(delta.x), 0), 1 - width)
        let newTop = min(max(top + Double(delta.y), 0), 1 - height)
        return CropBox(left: newLeft, top: newTop, right: newLeft + width, bottom: newTop + height)
    }

    func rect(in bounds: CGRect) -> CGRect {
        CGRect(x: bounds.minX + bounds.width * CGFloat(left), y: bounds.minY + bounds.height * CGFloat(top),
               width: bounds.width * CGFloat(width), height: bounds.height * CGFloat(height))
    }
}

enum CropRatio: String, CaseIterable, Identifiable {
    case free = "Free", original = "Original", square = "1:1", portrait = "4:5", wide = "16:9", tall = "9:16"
    var id: String { rawValue }

    private var value: Double? {
        switch self {
        case .free, .original: return nil
        case .square: return 1
        case .portrait: return 4.0 / 5
        case .wide: return 16.0 / 9
        case .tall: return 9.0 / 16
        }
    }

    /// The shape relative to a photo of this size. Nil means any shape.
    func ratio(in size: CGSize) -> Double? {
        self == .original ? 1 : value.map { $0 * Double(size.height) / Double(size.width) }
    }

    /// The same shape after turning the photo.
    var rotated: CropRatio {
        switch self {
        case .wide: return .tall
        case .tall: return .wide
        case .portrait: return .free
        default: return self
        }
    }
}

/// What a finger on the crop frame moves.
enum CropDrag: Equatable {
    case create, move, topLeft, topRight, bottomLeft, bottomRight

    init(at point: CGPoint, selection: CGRect, reach: CGFloat = 28) {
        let corners: [(CropDrag, CGPoint)] = [
            (.topLeft, CGPoint(x: selection.minX, y: selection.minY)), (.topRight, CGPoint(x: selection.maxX, y: selection.minY)),
            (.bottomLeft, CGPoint(x: selection.minX, y: selection.maxY)), (.bottomRight, CGPoint(x: selection.maxX, y: selection.maxY)),
        ]
        if let corner = corners.first(where: { hypot($0.1.x - point.x, $0.1.y - point.y) <= reach }) {
            self = corner.0
        } else {
            self = selection.contains(point) ? .move : .create
        }
    }

    /// `origin` is where the finger went down and `point` where it is now, both from 0 to 1.
    func crop(from start: CropBox, origin: CGPoint, point: CGPoint, ratio: Double?) -> CropBox {
        switch self {
        case .create: return .from(origin, to: point, ratio: ratio)
        case .move: return start.moved(by: CGPoint(x: point.x - origin.x, y: point.y - origin.y))
        case .topLeft: return .from(CGPoint(x: start.right, y: start.bottom), to: point, ratio: ratio)
        case .topRight: return .from(CGPoint(x: start.left, y: start.bottom), to: point, ratio: ratio)
        case .bottomLeft: return .from(CGPoint(x: start.right, y: start.top), to: point, ratio: ratio)
        case .bottomRight: return .from(CGPoint(x: start.left, y: start.top), to: point, ratio: ratio)
        }
    }
}

/// Rotation, flip, straighten and crop as one step from the original's pixels to the result's pixels.
/// Both are measured from the top left corner. Android equivalent: `editGeometry`.
struct EditFrame {
    let transform: CGAffineTransform
    let size: CGSize

    init(source: CGSize, edit: PhotoEdit, includesCrop: Bool = true) {
        let turns = edit.quarterTurns % 4
        let frame = turns % 2 == 0 ? source : CGSize(width: source.height, height: source.width)
        let zoom = Self.straightenZoom(frame, degrees: edit.straighten)
        var transform = CGAffineTransform(translationX: -source.width / 2, y: -source.height / 2)
            .concatenating(Self.quarterTurn(turns))
        if edit.isFlipped { transform = transform.concatenating(CGAffineTransform(scaleX: -1, y: 1)) }
        if edit.straighten != 0 {
            transform = transform.concatenating(CGAffineTransform(rotationAngle: CGFloat(edit.straighten) * .pi / 180))
                .concatenating(CGAffineTransform(scaleX: zoom, y: zoom))
        }
        transform = transform.concatenating(CGAffineTransform(translationX: frame.width / 2, y: frame.height / 2))
        guard includesCrop, let crop = edit.crop else {
            self.transform = transform
            size = frame
            return
        }
        let area = crop.rect(in: CGRect(origin: .zero, size: frame))
        let left = max(area.minX, 0).rounded(), top = max(area.minY, 0).rounded()
        self.transform = transform.concatenating(CGAffineTransform(translationX: -left, y: -top))
        size = CGSize(width: min(max(area.width.rounded(), 1), frame.width), height: min(max(area.height.rounded(), 1), frame.height))
    }

    /// How much longer a line gets.
    var scale: CGFloat { sqrt(abs(transform.a * transform.d - transform.b * transform.c)) }

    /// Exact, unlike `rotationAngle`, so an unstraightened photo isn't blurred.
    private static func quarterTurn(_ turns: Int) -> CGAffineTransform {
        switch turns {
        case 1: return CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
        case 2: return CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
        case 3: return CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
        default: return .identity
        }
    }

    /// Zooms a tilted photo just enough that no empty corners show.
    static func straightenZoom(_ frame: CGSize, degrees: Double) -> CGFloat {
        guard degrees != 0 else { return 1 }
        let angle = CGFloat(degrees) * .pi / 180
        let c = abs(cos(angle)), s = abs(sin(angle))
        let wide = (frame.width * c + frame.height * s) / frame.width
        let high = (frame.width * s + frame.height * c) / frame.height
        return max(wide, high) * 1.003
    }

    /// Where a photo sits when it is fitted in a view.
    static func fitted(_ size: CGSize, in container: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let scale = min(container.width / size.width, container.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: (container.width - width) / 2, y: (container.height - height) / 2, width: width, height: height)
    }
}

extension MarkupStroke {
    /// Turns a line on screen into a line on the original photo. `bounds` is where the edited photo is shown.
    init?(screenPoints: [CGPoint], bounds: CGRect, source: CGSize, edit: PhotoEdit, screenWidth: CGFloat, color: UInt32, isHighlighter: Bool) {
        guard !screenPoints.isEmpty, bounds.width > 0, bounds.height > 0 else { return nil }
        let frame = EditFrame(source: source, edit: edit)
        let inverse = frame.transform.inverted()
        let pixelsPerPoint = frame.size.width / bounds.width
        points = screenPoints.map { point in
            let pixel = CGPoint(x: (point.x - bounds.minX) * pixelsPerPoint, y: (point.y - bounds.minY) * pixelsPerPoint).applying(inverse)
            return CGPoint(x: pixel.x / source.width, y: pixel.y / source.height)
        }
        width = Double(screenWidth * pixelsPerPoint / frame.scale / min(source.width, source.height))
        self.color = color
        self.isHighlighter = isHighlighter
    }
}
