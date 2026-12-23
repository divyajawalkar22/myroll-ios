import Photos
import UIKit

/// Runs slow questions to the iPhone's photo database, one at a time and never on the main thread.
///
/// PhotoKit answers fetches and file-name lookups while the caller waits. When another part of the app
/// (or iOS itself) is using the database, that wait can last minutes, so a screen that asks directly freezes.
enum PhotoReader {
    private static let queue = DispatchQueue(label: "com.myroll.photo-reader", qos: .userInitiated)

    static func read<Value>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    /// Empty when iOS has no file name for the item.
    static func fileName(of asset: PHAsset) -> String {
        dispatchPrecondition(condition: .notOnQueue(.main))
        return PHAssetResource.assetResources(for: asset).first?.originalFilename ?? ""
    }

    /// The file people see as the photo or video: the edited version if there is one.
    static func mainResource(in resources: [PHAssetResource]) -> PHAssetResource? {
        let preferred: [PHAssetResourceType] = [.fullSizePhoto, .fullSizeVideo, .photo, .video]
        return preferred.lazy.compactMap { type in resources.first { $0.type == type } }.first ?? resources.first
    }

    /// Size in bytes, with the moving part of a Live Photo. Nil when iOS doesn't know it.
    @available(iOS 27, *)
    static func fileSize(of asset: PHAsset) -> Int64? {
        dispatchPrecondition(condition: .notOnQueue(.main))
        let resources = PHAssetResource.assetResources(for: asset)
        guard let size = mainResource(in: resources)?.dataSize else { return nil }
        let motion = resources.first { $0.type == .fullSizePairedVideo } ?? resources.first { $0.type == .pairedVideo }
        return Int64(size) + Int64(motion?.dataSize ?? 0)
    }

    /// A Live Photo with its moving part, downloaded from iCloud when needed. Nil when that fails.
    static func livePhoto(of asset: PHAsset, original: Bool = false) async -> PHLivePhoto? {
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        let size = original ? PHImageManagerMaximumSize : CGSize(width: 1600, height: 2400)
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestLivePhoto(for: asset, targetSize: size, contentMode: .aspectFit, options: options) { photo, info in
                // A small copy may come first. Only the last answer counts.
                if info?[PHImageResultIsDegradedKey] as? Bool == true { return }
                continuation.resume(returning: photo)
            }
        }
    }

    /// Name of the first user album containing the item. Empty when it is in none.
    static func albumName(of asset: PHAsset) -> String {
        dispatchPrecondition(condition: .notOnQueue(.main))
        return PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
            .firstObject?.localizedTitle ?? ""
    }
}
