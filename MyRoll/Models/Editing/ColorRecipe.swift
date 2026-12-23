import Foundation

/// Red, green and blue mixed into new values, plus an amount from 0 to 255 added to each.
/// Same numbers as Android's `ColorMatrix`.
struct ColorMatrix: Equatable {
    /// Three rows of: red, green, blue, added amount.
    var rows: [[Double]] = [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0]]

    static let identity = ColorMatrix()

    static func linear(_ scale: Double, _ added: Double) -> ColorMatrix {
        channels((scale, scale, scale), (added, added, added))
    }

    static func channels(_ scale: (Double, Double, Double), _ added: (Double, Double, Double)) -> ColorMatrix {
        ColorMatrix(rows: [[scale.0, 0, 0, added.0], [0, scale.1, 0, added.1], [0, 0, scale.2, added.2]])
    }

    static func saturation(_ amount: Double) -> ColorMatrix {
        let s = max(amount, 0)
        let r = 0.213 * (1 - s), g = 0.715 * (1 - s), b = 0.072 * (1 - s)
        return ColorMatrix(rows: [[r + s, g, b, 0], [r, g + s, b, 0], [r, g, b + s, 0]])
    }

    /// This one first, then `next`.
    func then(_ next: ColorMatrix) -> ColorMatrix {
        ColorMatrix(rows: next.rows.map { row in
            (0..<4).map { column in
                var sum = column == 3 ? row[3] : 0
                for index in 0..<3 { sum += row[index] * rows[index][column] }
                return sum
            }
        })
    }

    /// Part of the way from "no change" to this.
    func blended(_ strength: Double) -> ColorMatrix {
        let none = ColorMatrix.identity.rows
        return ColorMatrix(rows: rows.indices.map { r in
            rows[r].indices.map { none[r][$0] + (rows[r][$0] - none[r][$0]) * strength }
        })
    }

    /// For one color, from 0 to 255.
    func apply(_ r: Double, _ g: Double, _ b: Double) -> [Double] {
        rows.map { min(max($0[0] * r + $0[1] * g + $0[2] * b + $0[3], 0), 255) }
    }
}

extension PhotoFilter {
    var matrix: ColorMatrix {
        switch self {
        case .original: return .identity
        case .vivid: return .saturation(1.4).then(.linear(1.12, 128 * (1 - 1.12)))
        case .warm: return .channels((1.08, 1, 0.88), (10, 2, -8)).then(.saturation(1.05))
        case .cool: return .channels((0.9, 1, 1.1), (-8, 0, 10))
        case .mono: return .saturation(0).then(.linear(1.05, 128 * (1 - 1.05)))
        case .fade: return .linear(0.8, 38).then(.saturation(0.8))
        case .film: return .saturation(0.8).then(.linear(0.92, 18)).then(.channels((1.04, 1, 0.94), (4, 2, -2)))
        case .noir: return .saturation(0).then(.linear(1.45, 128 * (1 - 1.45) - 10))
        }
    }
}

/// The colour part of an edit as plain numbers. Android equivalent: `buildColorMatrix` and `applyToneCurve`.
extension PhotoEdit {
    var colorMatrix: ColorMatrix {
        var matrix = ColorMatrix.identity
        if let enhance {
            let scale = 1 / max(enhance.whitePoint - enhance.blackPoint, 0.25)
            matrix = matrix.then(.linear(scale, -enhance.blackPoint * 255 * scale)).then(.saturation(enhance.saturation))
        }
        if filter != .original, filterStrength > 0 { matrix = matrix.then(filter.matrix.blended(min(filterStrength, 1))) }
        let b = self[.brightness], c = self[.contrast], s = self[.saturation], w = self[.warmth], t = self[.tint]
        if b != 0 { matrix = matrix.then(.linear(1 + b * 0.15, b * 42)) }
        if c != 0 {
            let k = 1 + c * (c > 0 ? 0.6 : 0.5)
            matrix = matrix.then(.linear(k, 128 * (1 - k)))
        }
        if s != 0 { matrix = matrix.then(.saturation(1 + s)) }
        if w != 0 { matrix = matrix.then(.channels((1 + w * 0.1, 1, 1 - w * 0.1), (w * 12, w * 2, -w * 12))) }
        // Plus leans magenta, minus leans green.
        if t != 0 { matrix = matrix.then(.channels((1, 1 - t * 0.08, 1), (t * 6, -t * 14, t * 6))) }
        return matrix
    }

    var shadows: Double { min(max(self[.shadows] + (enhance?.shadowLift ?? 0), -1), 1) }

    /// How much lighter a pixel of this brightness gets. Both run from 0 to 1.
    static func toneShift(_ l: Double, shadows: Double, highlights: Double) -> Double {
        let dark = 6.75 * l * (1 - l) * (1 - l), light = 6.75 * l * l * (1 - l)
        return 0.32 * (shadows * dark + highlights * light)
    }

    /// Weights of a pixel and its eight neighbors. Nil when sharpness doesn't change.
    var sharpenWeights: [Double]? {
        let amount = self[.sharpen]
        guard amount != 0 else { return nil }
        let strength = amount > 0 ? amount * 1.6 : amount
        var weights = [Double](repeating: -strength / 9, count: 9)
        weights[4] += 1 + strength
        return weights
    }
}
