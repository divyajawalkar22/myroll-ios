import Foundation

/// One real lens, and the zoom it is called next to the main lens.
struct CameraLens: Equatable, Sendable {
    enum Kind: Sendable { case ultraWide, wide, telephoto }
    let kind: Kind
    let factor: Double
}

/// Zoom as people see it: 1 is the main lens. Android equivalent: `CameraZoom.kt`.
enum CameraZoom {
    /// The lenses of a camera that switches between them. iOS counts zoom from the widest lens,
    /// so `switchOvers` holds the zoom where each next lens takes over.
    static func lenses(_ kinds: [CameraLens.Kind], switchOvers: [Double]) -> [CameraLens] {
        guard !kinds.isEmpty, switchOvers.count >= kinds.count - 1 else {
            return [CameraLens(kind: kinds.first ?? .wide, factor: 1)]
        }
        // The main lens is called 1×.
        let main = kinds.firstIndex(of: .wide) ?? 0
        let unit = main == 0 ? 1 : switchOvers[main - 1]
        return kinds.indices.map { index in
            CameraLens(kind: kinds[index], factor: ((index == 0 ? 1 : switchOvers[index - 1]) / unit * 10).rounded() / 10)
        }
    }

    /// Zooming further than this only makes a picture blurry.
    static func maximum(_ lenses: [CameraLens], device: Double) -> Double {
        let longest = lenses.map(\.factor).max() ?? 1
        return min(device, longest > 1 ? max(longest * 5, 10) : 10)
    }

    /// The chips: .5 only with a wider lens, 2× when the camera can, and the real telephoto lens if there is one.
    static func stops(_ lenses: [CameraLens], maximum: Double) -> [Double] {
        var stops: [Double] = []
        if let widest = lenses.map(\.factor).min(), widest < 0.95 { stops.append(widest) }
        stops.append(1)
        let telephoto = lenses.map(\.factor).max() ?? 1
        if maximum >= 2, telephoto <= 1.05 || telephoto >= 3 { stops.append(2) }
        if telephoto > 1.05, telephoto <= maximum { stops.append(telephoto) }
        return stops
    }

    /// The lens that takes the picture at this zoom.
    static func lens(for zoom: Double, in lenses: [CameraLens]) -> CameraLens? {
        lenses.last { $0.factor <= zoom + 0.001 } ?? lenses.first
    }

    /// The chip nearest to a zoom, counted in doublings.
    static func activeStop(_ stops: [Double], zoom: Double) -> Double? {
        stops.min { abs(log($0) - log(max(zoom, 0.1))) < abs(log($1) - log(max(zoom, 0.1))) }
    }

    private static func number(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? "\(Int(rounded))" : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), rounded)
    }

    /// "1×", "2.4×"
    static func label(_ zoom: Double) -> String { number(zoom) + "×" }

    /// ".5", "1×", "2"
    static func chipLabel(_ stop: Double) -> String {
        if stop < 0.95 { return "." + "\(Int((stop * 10).rounded()))" }
        return stop == 1 ? "1×" : number(stop)
    }

    /// After dragging the dial. A drag of 90 points doubles the zoom.
    static let pointsPerDoubling = 90.0
    static func dragged(from start: Double, by points: Double, minimum: Double, maximum: Double) -> Double {
        min(max(start * pow(2, -points / pointsPerDoubling), minimum), max(maximum, minimum))
    }

    struct Tick: Equatable, Sendable {
        let zoom: Double
        let isMajor: Bool
        let label: String?
    }

    static func ticks(minimum: Double, maximum: Double) -> [Tick] {
        var ticks: [Tick] = []
        // Counted in hundredths, so the steps stay exact.
        let first = Int((minimum * 10).rounded()) * 10
        var value = first
        while Double(value) <= max(maximum, minimum) * 100 + 0.1 {
            let zoom = Double(value) / 100
            let isMajor = value % 100 == 0 || (value == first && zoom < 0.95)
            // High numbers sit too close together to name them all.
            let isNamed = isMajor && (value <= 1000 || value % 500 == 0)
            ticks.append(Tick(zoom: zoom, isMajor: isMajor, label: isNamed ? chipLabel(zoom) : nil))
            value += value < 200 ? 10 : value < 500 ? 25 : 50
        }
        return ticks
    }

    /// What a lens equals on a full-frame camera, from how wide it sees (in degrees) across a 4:3 picture.
    static func equivalentFocal(fieldOfView: Double) -> Double? {
        guard fieldOfView > 1, fieldOfView < 170 else { return nil }
        let across = 2 * tan(fieldOfView / 2 * .pi / 180)
        return 43.27 / (across * 1.25)
    }
}
