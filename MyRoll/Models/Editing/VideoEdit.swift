import Foundation

/// Trim, rotation and sound of a video. `start` and `end` run from 0 to 1.
struct VideoEdit: Equatable {
    var start = 0.0
    var end = 1.0
    var quarterTurns = 0
    var isMuted = false

    var hasChanges: Bool { self != VideoEdit() }

    /// Moves one end, but never closer than a second to the other.
    mutating func trim(start newStart: Double? = nil, end newEnd: Double? = nil, duration: Double) {
        let gap = min(1 / max(duration, 0.001), 1)
        if let newStart { start = min(max(newStart, 0), max(end - gap, 0)) }
        if let newEnd { end = max(min(newEnd, 1), min(start + gap, 1)) }
    }

    /// Turns a video track clockwise, keeping the picture's corner at zero.
    static func rotated(_ transform: CGAffineTransform, size: CGSize, quarterTurns: Int) -> CGAffineTransform {
        let quarter = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
        var turned = transform
        for _ in 0..<(quarterTurns % 4) { turned = turned.concatenating(quarter) }
        let frame = CGRect(origin: .zero, size: size).applying(turned)
        return turned.concatenating(CGAffineTransform(translationX: -frame.minX, y: -frame.minY))
    }
}
