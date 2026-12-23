import Foundation

/// The sliders of the Adjust tab. Values run from -1 to 1.
enum PhotoAdjustment: String, CaseIterable, Identifiable, Sendable {
    case brightness, contrast, highlights, shadows, saturation, warmth, tint, sharpen, vignette
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .brightness: return "sun.max"
        case .contrast: return "circle.lefthalf.filled"
        case .highlights: return "sun.max.fill"
        case .shadows: return "moon.fill"
        case .saturation: return "drop.halffull"
        case .warmth: return "thermometer.medium"
        case .tint: return "eyedropper"
        case .sharpen: return "triangle"
        case .vignette: return "smallcircle.filled.circle"
        }
    }
}

enum PhotoFilter: String, CaseIterable, Identifiable, Sendable {
    case original, vivid, warm, cool, mono, fade, film, noir
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Levels read from the photo when Enhance is turned on, so the preview and the saved file are the same.
struct AutoEnhance: Equatable, Sendable {
    let blackPoint: Double
    let whitePoint: Double
    let saturation: Double
    let shadowLift: Double

    /// `histogram` counts the pixels at each of 256 brightness levels. Same rules as Android `computeAutoEnhance`.
    init(histogram: [Int]) {
        let total = max(histogram.reduce(0, +), 1)
        func percentile(_ fraction: Double) -> Double {
            let target = Int(Double(total) * fraction)
            var running = 0
            for (level, count) in histogram.enumerated() {
                running += count
                if running > target { return Double(level) / 255 }
            }
            return 1
        }
        let sum = histogram.enumerated().reduce(0) { $0 + $1.offset * $1.element }
        let mean = Double(sum) / Double(total) / 255
        blackPoint = min(percentile(0.005) * 0.75, 0.16)
        whitePoint = max(1 - (1 - percentile(0.995)) * 0.75, 0.82)
        saturation = 1.12
        shadowLift = mean < 0.42 ? min((0.42 - mean) * 1.4, 0.35) : 0
    }
}

/// One line drawn on the photo. Points run from 0 to 1 over the upright original, before any crop or rotation,
/// so the line stays on the same spot at every size.
struct MarkupStroke: Equatable, Sendable {
    let points: [CGPoint]
    let color: UInt32
    /// Part of the photo's shorter side.
    let width: Double
    let isHighlighter: Bool

    static let highlighterOpacity = 0.4
}

/// Every change to a photo. The default value means "no change". Android equivalent: `PhotoEditSpec`.
struct PhotoEdit: Equatable, Sendable {
    var enhance: AutoEnhance?
    private(set) var adjustments: [PhotoAdjustment: Double] = [:]
    var filter = PhotoFilter.original
    var filterStrength = 1.0
    var crop: CropBox?
    var quarterTurns = 0
    var straighten = 0.0
    var isFlipped = false
    var strokes: [MarkupStroke] = []

    var isUnchanged: Bool { self == PhotoEdit() }

    subscript(adjustment: PhotoAdjustment) -> Double {
        get { adjustments[adjustment] ?? 0 }
        set {
            let value = min(max(newValue, -1), 1)
            adjustments[adjustment] = value == 0 ? nil : value
        }
    }

    /// A crop of the whole photo is no crop.
    var normalized: PhotoEdit {
        var edit = self
        if let crop, crop.isFull { edit.crop = nil }
        return edit
    }

    mutating func rotateClockwise() {
        quarterTurns = (quarterTurns + (isFlipped ? 3 : 1)) % 4
        crop = crop?.rotatedClockwise
    }

    /// Mirroring the picture also mirrors its angle and its crop.
    mutating func flip() {
        isFlipped.toggle()
        straighten = straighten == 0 ? 0 : -straighten
        crop = crop?.mirrored
    }
}

/// The edit and its undo steps. A whole slider or drag movement is one step. Android equivalent: `PhotoEditorState`.
struct EditHistory {
    private static let limit = 60

    private(set) var edit = PhotoEdit()
    private var past: [PhotoEdit] = []
    private var gestureStart: PhotoEdit?

    var canUndo: Bool { !past.isEmpty }
    var hasChanges: Bool { !edit.isUnchanged }

    mutating func update(_ next: PhotoEdit) {
        endGesture()
        let next = next.normalized
        guard next != edit else { return }
        push(edit)
        edit = next
    }

    /// While a finger is still moving.
    mutating func preview(_ next: PhotoEdit) {
        if gestureStart == nil { gestureStart = edit }
        edit = next
    }

    mutating func endGesture() {
        guard let start = gestureStart else { return }
        gestureStart = nil
        edit = edit.normalized
        if edit != start { push(start) }
    }

    mutating func undo() {
        gestureStart = nil
        if let last = past.popLast() { edit = last }
    }

    private mutating func push(_ edit: PhotoEdit) {
        past.append(edit)
        if past.count > Self.limit { past.removeFirst() }
    }
}
