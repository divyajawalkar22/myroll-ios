import CoreGraphics
import Foundation

// The camera's choices and rules as plain numbers, so they can be tested without a camera.
// Android equivalent: `CameraOptions.kt`.

enum CaptureMode: String, Codable, Sendable { case photo, video }

enum CameraAspect: String, CaseIterable, Codable, Sendable {
    case ratio3x4 = "3:4", ratio9x16 = "9:16", ratio1x1 = "1:1", ratio4x3 = "4:3", ratio16x9 = "16:9"

    var label: String { rawValue }

    /// Width divided by height, on an iPhone held upright.
    var ratio: Double {
        switch self {
        case .ratio3x4: return 3.0 / 4
        case .ratio9x16: return 9.0 / 16
        case .ratio1x1: return 1
        case .ratio4x3: return 4.0 / 3
        case .ratio16x9: return 16.0 / 9
        }
    }
}

/// A smaller frame inside the viewfinder, like a longer lens. Only what is inside is saved.
enum FrameLines: Int, CaseIterable, Codable, Sendable {
    case off = 0, wide = 28, classic = 35, normal = 50

    var label: String { self == .off ? "Off" : "\(rawValue)mm" }
    var next: FrameLines { Self.allCases[((Self.allCases.firstIndex(of: self) ?? 0) + 1) % Self.allCases.count] }

    /// The frame's share of the viewfinder. `baseFocal` is what the 1× lens equals on a full-frame camera.
    func scale(baseFocal: Double, zoom: Double) -> Double {
        self == .off ? 1 : min(max(baseFocal * zoom / Double(rawValue), 0.2), 1)
    }
}

enum CameraTimer: Int, CaseIterable, Codable, Sendable {
    case off = 0, three = 3, ten = 10
    var label: String { self == .off ? "Off" : "\(rawValue)s" }
}

/// Shutter speeds and ISO. Zero means the camera decides.
enum ManualSteps {
    /// Each is 1/x of a second.
    static let shutters = [0, 1000, 500, 250, 125, 60, 30, 15, 8, 4]
    static let isos = [0, 100, 200, 400, 800, 1600, 3200]

    static func shutterLabel(_ value: Int) -> String { value == 0 ? "Auto" : "1/\(value)" }
    static func isoLabel(_ value: Int) -> String { value == 0 ? "Auto" : "\(value)" }
}

/// What a lens can do by hand, in seconds and ISO.
struct ExposureLimits: Equatable, Sendable {
    var shortest: Double
    var longest: Double
    var lowestISO: Double
    var highestISO: Double

    var shutters: [Int] {
        ManualSteps.shutters.filter { $0 == 0 || (1 / Double($0) >= shortest && 1 / Double($0) <= longest) }
    }
    var isos: [Int] { ManualSteps.isos.filter { $0 == 0 || (Double($0) >= lowestISO && Double($0) <= highestISO) } }
}

struct ManualExposure: Equatable, Sendable {
    let seconds: Double
    let iso: Double

    /// The chosen values. One left on Auto is worked out from the last automatic exposure, so the brightness stays.
    static func make(shutter: Int, iso: Int, autoSeconds: Double, autoISO: Double, limits: ExposureLimits) -> ManualExposure? {
        guard shutter != 0 || iso != 0 else { return nil }
        let light = (autoSeconds > 0 ? autoSeconds : 1.0 / 60) * (autoISO > 0 ? autoISO : 400)
        // An automatic shutter stays at 1/15 or faster, so the picture on screen keeps moving.
        let seconds = shutter != 0 ? 1 / Double(shutter) : min(light / Double(iso), 1.0 / 15)
        let value = iso != 0 ? Double(iso) : light / seconds
        return ManualExposure(
            seconds: min(max(seconds, limits.shortest), limits.longest),
            iso: min(max(value, limits.lowestISO), limits.highestISO)
        )
    }
}

/// The part of an upright picture that is saved, as fractions of it.
struct SavedRegion: Equatable, Sendable {
    var left: Double
    var top: Double
    var width: Double
    var height: Double

    init(frameWidth: Double, frameHeight: Double, ratio: Double, scale: Double = 1) {
        let frameRatio = frameWidth / max(frameHeight, 1)
        let s = min(max(scale, 0.1), 1)
        width = (frameRatio > ratio ? ratio / frameRatio : 1) * s
        height = (frameRatio > ratio ? 1 : frameRatio / ratio) * s
        left = (1 - width) / 2
        top = (1 - height) / 2
    }

    var isWhole: Bool { width > 0.999 && height > 0.999 }

    /// In whole pixels. It is centered, so it is the same counted from the top or the bottom.
    func pixels(in size: CGSize) -> CGRect {
        let across = Double(size.width), down = Double(size.height)
        let w = min(max((width * across).rounded(), 1), across)
        let h = min(max((height * down).rounded(), 1), down)
        return CGRect(x: ((across - w) / 2).rounded(.down), y: ((down - h) / 2).rounded(.down), width: w, height: h)
    }
}

/// Size of a saved video: even numbers, and at most 1920 on the long side.
enum VideoSize {
    static func make(for region: CGSize, longest: Double = 1920) -> CGSize {
        let across = Double(region.width), down = Double(region.height)
        let scale = min(1, longest / max(across, down, 1))
        func even(_ value: Double) -> Double { max((value * scale / 2).rounded() * 2, 16) }
        return CGSize(width: even(across), height: even(down))
    }

    /// Same quality as Android: fewer bits for each frame at 60 frames a second.
    static func bitRate(for size: CGSize, fps: Int) -> Int {
        let bits = Double(size.width) * Double(size.height) * Double(fps) * (fps > 30 ? 0.14 : 0.2)
        return Int(min(max(bits, 1_000_000), 30_000_000))
    }
}

/// One way a camera can record video.
struct VideoFormat: Equatable, Sendable {
    let width: Int
    let height: Int
    let fastest: Double
    let fieldOfView: Double

    /// The best one of the wanted shape: up to 1920 wide, seeing the most, and not made for slow motion.
    static func best(in formats: [VideoFormat], wide: Bool, fps: Double) -> Int? {
        let fitting = formats.indices.filter { index in
            let f = formats[index]
            let isShape = wide ? f.width * 9 == f.height * 16 : f.width * 3 == f.height * 4
            return isShape && f.width <= 1920 && f.width >= 1280 && f.fastest >= fps
        }
        return fitting.max { a, b in
            let x = formats[a], y = formats[b]
            if x.width != y.width { return x.width < y.width }
            if abs(x.fieldOfView - y.fieldOfView) > 0.5 { return x.fieldOfView < y.fieldOfView }
            return x.fastest > y.fastest
        }
    }
}

/// How far the iPhone is from level. Android equivalent: `rememberLevelState`.
struct LevelReading: Equatable, Sendable {
    var tilt = 0.0
    /// Lying flat, where a level line means nothing.
    var isFlat = false
    var isLevel: Bool { abs(tilt) < 1 }

    init() {}

    /// Gravity as iOS reports it: straight down is -1 on `y` when the iPhone is upright.
    init(x: Double, y: Double, z: Double) {
        let gravity = max((x * x + y * y + z * z).squareRoot(), 0.01)
        isFlat = abs(z) / gravity > 0.92
        let roll = atan2(-x, -y) * 180 / .pi
        // Measured from the nearest upright or sideways position.
        tilt = roll - (roll / 90).rounded() * 90
    }
}

/// What the camera remembers between visits.
struct CameraSettings: Codable, Equatable, Sendable {
    var flash = false
    var timer = CameraTimer.off
    var aspect = CameraAspect.ratio3x4
    var frameLines = FrameLines.off
    var grid = false
    var level = false
    var dateStamp = false
    /// -100 (cool) to 100 (warm).
    var temperature = 0
    /// -50 (green) to 50 (magenta).
    var tint = 0
    var shutter = 0
    var iso = 0
    var fps60 = false
    /// Off is silent, like Android. Only used where iOS lets an app be silent.
    var shutterSound = false
    var front = false

    var isManual: Bool { shutter != 0 || iso != 0 }

    /// Everything back to default. The front or back camera stays.
    func reset() -> CameraSettings {
        var fresh = CameraSettings()
        fresh.front = front
        return fresh
    }

    private static let key = "myroll.camera.v1"

    static func load(from defaults: UserDefaults = .standard) -> CameraSettings {
        guard let data = defaults.data(forKey: key), var saved = try? JSONDecoder().decode(CameraSettings.self, from: data) else {
            return CameraSettings()
        }
        saved.temperature = min(max(saved.temperature, -100), 100)
        saved.tint = min(max(saved.tint, -50), 50)
        if !ManualSteps.shutters.contains(saved.shutter) { saved.shutter = 0 }
        if !ManualSteps.isos.contains(saved.iso) { saved.iso = 0 }
        return saved
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
