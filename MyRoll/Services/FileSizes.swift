import AVFoundation
import Foundation
import Observation
import Photos

/// File sizes of photos and videos, for the Largest and Smallest orders and the session recap.
///
/// Reading a size is slow for a large library, so each one is read once in the background and remembered
/// until the item changes. Items that are only in iCloud can have no known size.
@MainActor
@Observable
final class FileSizes {
    private struct Record: Codable {
        let bytes: Int64
        /// When the item last changed. A newer date means the size must be read again.
        let modified: Double
    }

    /// Every size of the library was read at least once, so it can be ordered by size.
    private(set) var isReady = false
    /// Goes up whenever a round of reading finishes.
    private(set) var version = 0
    private(set) var readCount = 0
    private(set) var totalCount = 0

    @ObservationIgnored private var records: [String: Record] = [:]
    /// Items iOS had no size for. Tried again on the next launch.
    @ObservationIgnored private var unknown: Set<String> = []
    @ObservationIgnored private var cacheOpened = false
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("myroll-file-sizes.json")
    }

    func bytes(of item: MediaItem) -> Int64? { records[item.id]?.bytes }

    /// Reads the sizes that are missing. When its task is cancelled it stops, and later continues where it left off.
    func load(_ items: [MediaItem]) async {
        await openCache()
        let missing = items.filter { needsReading($0) }
        if missing.isEmpty {
            if !isReady { isReady = true }
            return
        }
        totalCount = missing.count
        readCount = 0
        for start in stride(from: 0, to: missing.count, by: 20) {
            guard !Task.isCancelled else { break }
            let step = Array(missing[start..<min(start + 20, missing.count)])
            await read(step)
            readCount = start + step.count
        }
        await saveCache()
        guard !Task.isCancelled else { return }
        isReady = true
        version += 1
    }

    /// One size, for an item on screen.
    func load(_ item: MediaItem) async -> Int64? {
        await openCache()
        if needsReading(item) { await read([item]) }
        return bytes(of: item)
    }

    private func modified(_ item: MediaItem) -> Double { item.asset.modificationDate?.timeIntervalSinceReferenceDate ?? 0 }

    private func needsReading(_ item: MediaItem) -> Bool {
        if let record = records[item.id] { return record.modified != modified(item) }
        return !unknown.contains(item.id)
    }

    private func read(_ items: [MediaItem]) async {
        let sizes = await Self.sizes(of: items.map(\.asset))
        for (item, size) in zip(items, sizes) {
            if let size {
                records[item.id] = Record(bytes: size, modified: modified(item))
            } else {
                records[item.id] = nil
                unknown.insert(item.id)
            }
        }
    }

    // MARK: Cache

    private func openCache() async {
        guard !cacheOpened else { return }
        cacheOpened = true
        let url = fileURL
        let saved = await Task.detached {
            (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String: Record].self, from: $0) } ?? [:]
        }.value
        records.merge(saved) { new, _ in new }
    }

    private func saveCache() async {
        let url = fileURL, current = records
        await Task.detached {
            if let data = try? JSONEncoder().encode(current) { try? data.write(to: url, options: .atomic) }
        }.value
    }

    // MARK: Reading

    private nonisolated static func sizes(of assets: [PHAsset]) async -> [Int64?] {
        var sizes = [Int64?](repeating: nil, count: assets.count)
        if #available(iOS 27, *) {
            sizes = await PhotoReader.read { assets.map { PhotoReader.fileSize(of: $0) } }
        }
        // Older versions of iOS have no size to ask for, so MyRoll measures the file. Four at a time.
        let missing = sizes.indices.filter { sizes[$0] == nil }
        for start in stride(from: 0, to: missing.count, by: 4) {
            guard !Task.isCancelled else { break }
            let step = missing[start..<min(start + 4, missing.count)]
            await withTaskGroup(of: (Int, Int64?).self) { group in
                for index in step {
                    let asset = assets[index]
                    group.addTask { (index, await measure(asset)) }
                }
                for await (index, size) in group { sizes[index] = size }
            }
        }
        return sizes
    }

    /// Size of the file on this iPhone. Never downloads from iCloud.
    private nonisolated static func measure(_ asset: PHAsset) async -> Int64? {
        let url: URL? = await withCheckedContinuation { continuation in
            if asset.mediaType == .video {
                let options = PHVideoRequestOptions()
                options.isNetworkAccessAllowed = false
                PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                    continuation.resume(returning: (video as? AVURLAsset)?.url)
                }
            } else {
                let options = PHContentEditingInputRequestOptions()
                options.isNetworkAccessAllowed = false
                asset.requestContentEditingInput(with: options) { input, _ in
                    continuation.resume(returning: input?.fullSizeImageURL)
                }
            }
        }
        guard let size = try? url?.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return nil }
        return Int64(size)
    }
}
