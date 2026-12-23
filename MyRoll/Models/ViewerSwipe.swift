import CoreGraphics

/// The sorter's gesture rules, with the same numbers as Android `ViewerMotion` and `MediaStage`.
enum ViewerSwipe {
    enum Outcome: Equatable {
        case next, previous, trash, undo, refresh, none
    }

    /// What the sorter can do with a swipe right now.
    struct Limits: Equatable {
        var hasNext = true
        var hasPrevious = true
        var canTrash = true
        var canUndo = false
        var canRefresh = false
    }

    /// Undo ignores touches that start here, so it never competes with swiping back from the edge.
    static let edge: CGFloat = 32
    static let pullDistance: CGFloat = 110
    private static let pageDistance: CGFloat = 26

    static func startsAwayFromEdge(x: CGFloat, width: CGFloat) -> Bool {
        x >= edge && x <= width - edge
    }

    /// Far enough and clearly sideways.
    static func reachesSideways(_ distance: CGFloat, across: CGFloat, width: CGFloat) -> Bool {
        width > 0 && distance >= width * 0.26 && distance > abs(across) * 1.18
    }

    /// What letting go here would do.
    static func outcome(of drag: CGSize, startX: CGFloat, width: CGFloat, limits: Limits) -> Outcome {
        let x = drag.width, y = drag.height
        if limits.canUndo, startsAwayFromEdge(x: startX, width: width), reachesSideways(x, across: y, width: width) {
            return .undo
        }
        if limits.canTrash, reachesSideways(-x, across: y, width: width) { return .trash }
        guard abs(y) > abs(x) * 1.25 else { return .none }
        if y < -pageDistance { return limits.hasNext ? .next : .none }
        if y > pageDistance, limits.hasPrevious { return .previous }
        if y > pullDistance, limits.canRefresh, !limits.hasPrevious { return .refresh }
        return .none
    }

    /// How the photo sits under the finger.
    struct Pose: Equatable {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var degrees: Double = 0
    }

    static func pose(of drag: CGSize, startX: CGFloat, size: CGSize, limits: Limits) -> Pose {
        guard size.width > 0 else { return Pose() }
        let x = drag.width, y = drag.height
        if abs(x) >= abs(y) {
            let permitted = x < 0 ? limits.canTrash : limits.canUndo && startsAwayFromEdge(x: startX, width: size.width)
            let side: CGFloat = x < 0 ? -1 : 1
            let travel = min(abs(x) / size.width, permitted ? 0.72 : 0.32)
            guard permitted else { return Pose(x: side * size.width * travel * 0.25) }
            // The photo swings away on a small arc, like a card.
            let arc = travel * travel
            return Pose(x: side * size.width * (travel - 0.23 * arc), y: size.width * 0.22 * arc, degrees: Double(side * 22 * arc))
        }
        let atEnd = y < 0 ? !limits.hasNext : !limits.hasPrevious
        guard atEnd else { return Pose(y: max(-size.height, min(size.height, y))) }
        let limit = size.height * 0.07
        return Pose(y: max(-limit, min(limit, y * 0.28)))
    }
}

/// Zooming a photo or video in the viewer. Android equivalent: `viewerZoom`.
enum ViewerZoom {
    static let maximum: CGFloat = 8

    static func scale(_ value: CGFloat) -> CGFloat { min(maximum, max(1, value)) }

    /// The new offset when the scale changes around `focus` (measured from the middle of the screen),
    /// so the spot under the fingers stays under the fingers.
    static func offset(_ offset: CGSize, from old: CGFloat, to new: CGFloat, focus: CGPoint) -> CGSize {
        let ratio = new / max(old, 0.001)
        return CGSize(width: (offset.width - focus.x) * ratio + focus.x, height: (offset.height - focus.y) * ratio + focus.y)
    }

    /// Keeps the edges of the picture (not of its black bars) from coming past the edges of the screen.
    static func clamped(_ offset: CGSize, scale: CGFloat, content: CGSize, in size: CGSize) -> CGSize {
        guard content.width > 0, content.height > 0, size.width > 0, size.height > 0 else { return .zero }
        let fit = min(size.width / content.width, size.height / content.height)
        let maxX = max(0, (content.width * fit * scale - size.width) / 2)
        let maxY = max(0, (content.height * fit * scale - size.height) / 2)
        return CGSize(width: max(-maxX, min(maxX, offset.width)), height: max(-maxY, min(maxY, offset.height)))
    }
}
