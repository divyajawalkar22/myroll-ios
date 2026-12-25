import ImageIO
import SwiftUI
import UIKit

/// The photos that ship with MyRoll, for onboarding and the Pro page. Never the person's own.
/// The files keep Android's names. Android has some of them twice under another name; here each exists once.
enum SampleImage: String, CaseIterable, Sendable {
    case kitten = "onb_pool_01"
    case lakeTrail = "onb_pool_02"
    case koi = "onb_pool_03"
    case leafKitten = "onb_pool_04"
    case peak = "onb_pool_06"
    case forest = "onb_pool_07"
    case catPuddle = "onb_pool_08"
    case puppy = "onb_pool_12"
    case candles = "onb_pool_13"
    case lakeSit = "onb_pool_14"
    case waffles = "onb_pool_18"
    case dogTulips = "onb_pool_19"
    case catBench = "onb_pool_20"
    case elevator = "onb_pool_21"
    case paintedHands = "onb_pool_22"
    case sparklers = "onb_pool_23"
    case scarfCat = "onb_mission_cleanup"
    case birthdayWall = "onb_mission_find"
    case livingRoom = "onb_mission_organize"
    case sunset = "onb_mission_relive"
    case sea = "onb_peek_1"
    case birthdayGirl = "onb_peek_2"
    case retriever = "onb_peek_3"
    case deer = "onb_practice_1"
    case valley = "onb_practice_3"
    case woodsWalk = "onb_album_trips"
    case puppyBox = "onb_album_pets"

    /// The moving walls show these: six for each of the four columns.
    static let roll: [SampleImage] = [
        .kitten, .peak, .birthdayGirl, .elevator, .livingRoom, .forest,
        .dogTulips, .lakeTrail, .sunset, .candles, .waffles, .scarfCat,
        .koi, .deer, .paintedHands, .catPuddle, .retriever, .valley,
        .catBench, .lakeSit, .birthdayWall, .puppy, .sea, .leafKitten,
    ]
}

/// Reads sample photos in the background, no larger than needed, and keeps recent ones.
@MainActor
final class SampleImageLoader {
    static let shared = SampleImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private var running: [String: Task<UIImage?, Never>] = [:]

    private init() { cache.totalCostLimit = 64 * 1024 * 1024 }

    static func key(_ photo: SampleImage, width: Int) -> String { "\(photo.rawValue)@\(width)" }

    func cached(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }

    func load(_ photo: SampleImage, width: Int) async -> UIImage? {
        let key = Self.key(photo, width: width)
        if let image = cached(key) { return image }
        if let task = running[key] { return await task.value }
        let name = photo.rawValue
        let task = Task.detached(priority: .userInitiated) { SampleImageLoader.decode(name, width: width) }
        running[key] = task
        let image = await task.value
        running[key] = nil
        if let image {
            cache.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height * 4))
        }
        return image
    }

    /// Called when onboarding ends, so its photos don't stay in memory.
    func clear() { cache.removeAllObjects() }

    nonisolated static func decode(_ name: String, width: Int) -> UIImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // Every sample photo is 720 × 1280. ImageIO asks for the longer side.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(width, 720) * 16 / 9,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

/// A sample photo that fills the space it gets. `width` is in pixels.
struct SamplePhoto: View {
    let photo: SampleImage
    var width = 540

    @State private var loaded: UIImage?
    @State private var loadedKey = ""

    var body: some View {
        let key = SampleImageLoader.key(photo, width: width)
        let image = loadedKey == key ? loaded : SampleImageLoader.shared.cached(key)
        Palette.placeholder
            .overlay {
                // Its cut-off edges would still take touches meant for what is next to it.
                if let image { Image(uiImage: image).resizable().scaledToFill().allowsHitTesting(false) }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: key) {
                let image = await SampleImageLoader.shared.load(photo, width: width)
                guard !Task.isCancelled else { return }
                loaded = image
                loadedKey = key
            }
    }
}
