import Foundation

/// The arithmetic behind "Similar shots" and "Possibly blurry". Same rules as Android `GalleryReviewAnalyzer`.
enum PhotoCheck {
    static let blurLimit = 35.0
    static let similarDistance = 9
    static let similarWindow: TimeInterval = 6 * 60 * 60
    static let largeFileBytes: Int64 = 50 * 1024 * 1024

    /// A small picture as brightness values (0–255), row by row.
    struct Gray: Sendable {
        let pixels: [Int]
        let width: Int
        let height: Int

        /// `rgba` has 4 bytes for each pixel.
        init(rgba: [UInt8], width: Int, height: Int) {
            pixels = (0..<(width * height)).map { index -> Int in
                let red = Int(rgba[index * 4]), green = Int(rgba[index * 4 + 1]), blue = Int(rgba[index * 4 + 2])
                let sum: Int = 77 * red + 150 * green + 29 * blue
                return sum >> 8
            }
            self.width = width
            self.height = height
        }

        init(pixels: [Int], width: Int, height: Int) {
            self.pixels = pixels
            self.width = width
            self.height = height
        }
    }

    /// Low values mean few sharp edges, so the photo may be blurry.
    static func sharpness(_ image: Gray) -> Double {
        guard image.width >= 3, image.height >= 3 else { return .greatestFiniteMagnitude }
        let w = image.width
        var sum = 0.0, squares = 0.0
        for y in 1..<image.height - 1 {
            for x in 1..<w - 1 {
                let i = y * w + x
                let sides: Int = image.pixels[i - 1] + image.pixels[i + 1]
                let ends: Int = image.pixels[i - w] + image.pixels[i + w]
                let edge = Double(4 * image.pixels[i] - sides - ends)
                sum += edge
                squares += edge * edge
            }
        }
        let count = Double((w - 2) * (image.height - 2))
        let mean = sum / count
        return max(0, squares / count - mean * mean)
    }

    /// 64 bits that stay nearly the same for nearly the same picture.
    static func fingerprint(_ image: Gray) -> UInt64? {
        guard image.width >= 2, image.height >= 1 else { return nil }
        func average(_ cx: Int, _ cy: Int) -> Int {
            let left = cx * image.width / 9, top = cy * image.height / 8
            let right = min(max((cx + 1) * image.width / 9, left + 1), image.width)
            let bottom = min(max((cy + 1) * image.height / 8, top + 1), image.height)
            var sum = 0, count = 0
            for y in top..<max(top, bottom) {
                for x in left..<max(left, right) {
                    sum += image.pixels[y * image.width + x]
                    count += 1
                }
            }
            return count == 0 ? 0 : sum / count
        }
        var hash: UInt64 = 0
        for y in 0..<8 {
            for x in 0..<8 where average(x, y) > average(x + 1, y) { hash |= 1 << UInt64(y * 8 + x) }
        }
        return hash
    }

    struct Print: Sendable {
        let id: String
        let date: Date
        let hash: UInt64
    }

    /// Photos that look alike and were taken within six hours of each other. Biggest group first, newest photo first.
    static func similarGroups(_ prints: [Print]) -> [[String]] {
        var parent = Array(prints.indices)
        func root(_ index: Int) -> Int {
            var current = index
            while parent[current] != current { current = parent[current] }
            return current
        }
        for a in prints.indices {
            for b in prints.indices where b < a {
                guard abs(prints[a].date.timeIntervalSince(prints[b].date)) <= similarWindow,
                      (prints[a].hash ^ prints[b].hash).nonzeroBitCount <= similarDistance else { continue }
                parent[root(a)] = root(b)
            }
        }
        let groups = Dictionary(grouping: prints.indices, by: root).values.filter { $0.count > 1 }
        return groups
            .sorted { ($0.count, $1[0]) > ($1.count, $0[0]) }
            .map { group in group.map { prints[$0] }.sorted { $0.date > $1.date }.map(\.id) }
    }
}
