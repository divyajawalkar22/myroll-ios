import Foundation
import Photos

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

    /// Name of the first user album containing the item. Empty when it is in none.
    static func albumName(of asset: PHAsset) -> String {
        dispatchPrecondition(condition: .notOnQueue(.main))
        return PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
            .firstObject?.localizedTitle ?? ""
    }
}
