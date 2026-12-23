import CryptoKit
import Foundation
import Observation
import Photos
import UIKit

enum ReviewCategory: String, Hashable {
    case copies = "Exact copies", similar = "Similar shots", blurry = "Possibly blurry", large = "Large files"
}

/// Finds copies, similar shots, blurry photos and large files among the newest items, on this iPhone.
/// It only suggests: nothing is ever changed. Android equivalent: `GalleryReviewAnalyzer` + `HomeViewModel`.
@MainActor
@Observable
final class GalleryReview {
    struct Findings: Codable, Equatable {
        var copies: [[String]] = []
        var similar: [[String]] = []
        var blurry: [String] = []
        var large: [String] = []
        /// Items that couldn't be checked, mostly because they are only in iCloud.
        var skipped = 0

        func ids(in category: ReviewCategory) -> [String] {
            switch category {
            case .copies: return copies.flatMap { $0 }
            case .similar: return similar.flatMap { $0 }
            case .blurry: return blurry
            case .large: return large
            }
        }
    }

    private struct Saved: Codable {
        let key: String
        let findings: Findings
    }

    /// How many of the newest items are checked, to keep it quick.
    static let limit = 300

    private(set) var findings: Findings? {
        didSet { version += 1 }
    }
    private(set) var version = 0
    private(set) var isChecking = false
    @ObservationIgnored private var checkedKey: String?
    private let fileURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("myroll-review.json")

    /// Checks again only when the newest items changed. Stops when its task is cancelled.
    func check(_ library: PhotoLibrary) async {
        let items = Array(library.items.prefix(Self.limit))
        let key = Self.key(for: items)
        guard key != checkedKey else { return }
        isChecking = true
        defer { isChecking = false }

        let url = fileURL
        if checkedKey == nil {
            let saved = await Task.detached {
                (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
            }.value
            if let saved, saved.key == key {
                findings = saved.findings
                checkedKey = key
                return
            }
        }

        await library.sizes.load(items)
        guard !Task.isCancelled else { return }
        let sizes = items.map { library.sizes.bytes(of: $0) ?? 0 }
        let assets = items.map(\.asset)
        let work = Task.detached(priority: .utility) { await Self.analyze(assets, sizes: sizes) }
        let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        guard !Task.isCancelled, let result else { return }
        findings = result
        checkedKey = key
        await Task.detached {
            if let data = try? JSONEncoder().encode(Saved(key: key, findings: result)) { try? data.write(to: url, options: .atomic) }
        }.value
    }

    private static func key(for items: [MediaItem]) -> String {
        var hash: UInt64 = 0
        for item in items {
            hash = hash &* 31 &+ Shuffle.rank(item.id, seed: Int(item.asset.modificationDate?.timeIntervalSinceReferenceDate ?? 0))
        }
        return "\(items.count)-\(hash)"
    }

    // MARK: Checking

    /// Nil when cancelled.
    private nonisolated static func analyze(_ assets: [PHAsset], sizes: [Int64]) async -> Findings? {
        var found = Findings()
        found.large = assets.indices.filter { sizes[$0] >= PhotoCheck.largeFileBytes }
            .sorted { sizes[$0] > sizes[$1] }
            .map { assets[$0].localIdentifier }

        // Only files of exactly the same size can be copies, so only those are read.
        let sameSize = Dictionary(grouping: assets.indices.filter { sizes[$0] > 0 }) { sizes[$0] }.values.filter { $0.count > 1 }
        var copies: [(ids: [String], extraBytes: Int64)] = []
        for group in sameSize {
            var byDigest: [String: [Int]] = [:]
            for index in group.sorted() {
                guard !Task.isCancelled else { return nil }
                if let digest = await fileDigest(of: assets[index]) { byDigest[digest, default: []].append(index) } else { found.skipped += 1 }
            }
            for same in byDigest.values where same.count > 1 {
                copies.append((same.map { assets[$0].localIdentifier }, sizes[same[0]] * Int64(same.count - 1)))
            }
        }
        found.copies = copies.sorted { $0.extraBytes > $1.extraBytes }.map(\.ids)

        let copyIDs = Set(found.copies.flatMap { $0 })
        var prints: [PhotoCheck.Print] = []
        for asset in assets where asset.mediaType == .image && !copyIDs.contains(asset.localIdentifier) {
            guard !Task.isCancelled else { return nil }
            guard let image = await grayThumbnail(of: asset) else {
                found.skipped += 1
                continue
            }
            if PhotoCheck.sharpness(image) < PhotoCheck.blurLimit { found.blurry.append(asset.localIdentifier) }
            if let date = asset.creationDate, let hash = PhotoCheck.fingerprint(image) {
                prints.append(PhotoCheck.Print(id: asset.localIdentifier, date: date, hash: hash))
            }
        }
        found.similar = PhotoCheck.similarGroups(prints)
        return found
    }

    private final class FileHasher: @unchecked Sendable {
        var sha = SHA256()
    }

    /// Never downloads from iCloud. Nil when the file isn't on this iPhone.
    private nonisolated static func fileDigest(of asset: PHAsset) async -> String? {
        let resource = await PhotoReader.read { PhotoReader.mainResource(in: PHAssetResource.assetResources(for: asset)) }
        guard let resource else { return nil }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        let hasher = FileHasher()
        return await withCheckedContinuation { continuation in
            PHAssetResourceManager.default().requestData(for: resource, options: options) { data in
                hasher.sha.update(data: data)
            } completionHandler: { error in
                continuation.resume(returning: error == nil ? hasher.sha.finalize().map { String(format: "%02x", $0) }.joined() : nil)
            }
        }
    }

    private nonisolated static func grayThumbnail(of asset: PHAsset) async -> PhotoCheck.Gray? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = false
        let image: UIImage? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 128, height: 128), contentMode: .aspectFit, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
        guard let picture = image?.cgImage else { return nil }
        let width = picture.width, height = picture.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? PhotoCheck.Gray(rgba: bytes, width: width, height: height) : nil
    }
}
