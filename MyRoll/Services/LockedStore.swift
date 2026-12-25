import AVFoundation
import Foundation
import ImageIO
import Observation
import UIKit

/// The Locked album for the screens: what is in it, and moving items in and out.
/// Android equivalent: `LockedViewModel`, and `lock` in `MediaActionsViewModel`.
@MainActor
@Observable
final class LockedStore {
    enum Work: Equatable {
        /// Copying item `number` of `total`.
        case copying(number: Int, total: Int)
        /// Waiting for the user's answer to iOS.
        case asking
        case returning(number: Int, total: Int)
        case deleting
    }

    private(set) var contents = LockedContents()
    private(set) var work: Work?
    /// The folder itself couldn't be read.
    private(set) var hasFailed = false

    var isWorking: Bool { work != nil }
    var items: [LockedItem] { contents.items }
    /// Something is in there, so it opens without Pro. Also when it can't be read, because then nobody knows.
    var hasContents: Bool { !contents.isEmpty || hasFailed }

    @ObservationIgnored private let vault: LockedVault
    @ObservationIgnored private let small = LockedPictures()
    /// Full-screen pictures don't wait for the grid.
    @ObservationIgnored private let large = LockedPictures()
    @ObservationIgnored private let pictures = NSCache<NSString, UIImage>()
    /// Goes up when pictures are forgotten, so one that was still loading isn't kept.
    @ObservationIgnored private var pictureRound = 0
    @ObservationIgnored private var starting: Task<LockedLeftovers, Never>?
    @ObservationIgnored private var locking: Task<LockOutcome, Never>?

    init(vault: LockedVault? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.vault = vault ?? LockedVault(folder: support.appendingPathComponent("Locked", isDirectory: true), keys: LockedKeychain(), library: LockedPhotos())
        pictures.totalCostLimit = 40 * 1024 * 1024
    }

    // MARK: Starting

    /// Settles what an earlier run left half done. Every other step waits for this.
    func start(library: PhotoLibrary, metadata: MetadataStore) async {
        guard starting == nil else { return await waitUntilReady() }
        let vault = self.vault
        let task = Task { (try? await vault.settleLeftovers()) ?? LockedLeftovers() }
        starting = task
        let leftovers = await task.value
        forget(leftovers.locked, library: library, metadata: metadata)
        for item in leftovers.returned { giveBackTags(item, metadata: metadata) }
        await reload()
    }

    private func waitUntilReady() async { _ = await starting?.value }

    func reload() async {
        do {
            contents = try await vault.contents()
            hasFailed = false
        } catch {
            hasFailed = true
        }
    }

    private func forget(_ ids: [String], library: PhotoLibrary, metadata: MetadataStore) {
        guard !ids.isEmpty else { return }
        library.forget(ids)
        metadata.forget(ids)
    }

    private func giveBackTags(_ item: LockedReturned, metadata: MetadataStore) {
        guard !item.tags.isEmpty else { return }
        for id in item.assetIDs { metadata.setTags(item.tags, for: id) }
    }

    // MARK: Moving in and out

    /// Returns what to tell the user, and the ids that are now locked. Nil when other work is still going on.
    func lock(_ items: [MediaItem], library: PhotoLibrary, metadata: MetadataStore) async -> LockResult? {
        guard work == nil, !items.isEmpty else { return nil }
        work = .copying(number: 1, total: items.count)
        defer { work = nil }
        await waitUntilReady()
        guard starting != nil else { return nil }
        let ids = items.map(\.id)
        let tags = Dictionary(ids.map { ($0, metadata.tags(for: $0)) }, uniquingKeysWith: { first, _ in first })
        let vault = self.vault
        let task = Task {
            await vault.lock(ids, tags: tags) { done in
                Task { @MainActor [weak self] in self?.showProgress(done, of: ids.count) }
            }
        }
        locking = task
        let awake = StayAwake()
        let outcome = await task.value
        awake.end()
        locking = nil
        forget(outcome.locked, library: library, metadata: metadata)
        await reload()
        return LockResult(outcome: outcome, total: ids.count)
    }

    private func showProgress(_ done: Int, of total: Int) {
        // Late news about copying must not replace what came after it.
        guard locking != nil, case .copying(let number, _) = work else { return }
        if done >= total { work = .asking } else if done + 1 > number { work = .copying(number: done + 1, total: total) }
    }

    /// Stops copying. Once iOS asks its question, the answer there decides.
    func cancelLocking() { locking?.cancel() }

    /// Puts items back in Photos. Returns what to tell the user.
    func unlock(_ items: [LockedItem], metadata: MetadataStore) async -> String? {
        guard work == nil, !items.isEmpty else { return nil }
        defer { work = nil }
        var returned = 0
        var failure: String?
        let awake = StayAwake()
        for (index, item) in items.enumerated() {
            work = .returning(number: index + 1, total: items.count)
            do {
                giveBackTags(try await vault.unlock(item.id), metadata: metadata)
                returned += 1
            } catch {
                if failure == nil { failure = (error as? LockedError ?? .notRestored).errorDescription }
            }
        }
        awake.end()
        await reload()
        guard let failure else { return "Unlocked \(Self.count(returned))" }
        return returned == 0 ? failure : "Unlocked \(Self.count(returned)). \(failure)"
    }

    func deletePermanently(_ items: [LockedItem]) async -> String? {
        guard work == nil, !items.isEmpty else { return nil }
        work = .deleting
        defer { work = nil }
        let deleted = (try? await vault.deletePermanently(items.map(\.id))) ?? 0
        await reload()
        return deleted > 0 ? "Permanently deleted \(Self.count(deleted))" : "Couldn’t delete. Nothing was changed."
    }

    nonisolated static func count(_ number: Int) -> String { number == 1 ? "1 item" : "\(number.formatted()) items" }

    // MARK: Pictures

    /// Decrypted in memory only.
    func thumbnail(of item: LockedItem, side: Int) async -> UIImage? {
        let name = "\(item.id)_\(side)" as NSString
        if let ready = pictures.object(forKey: name) { return ready }
        let round = pictureRound
        guard let picture = await small.picture(of: item, side: side, in: vault) else { return nil }
        if round == pictureRound { pictures.setObject(picture, forKey: name, cost: Int(picture.size.width * picture.size.height * 4)) }
        return picture
    }

    func fullPicture(of item: LockedItem) async -> UIImage? { await large.picture(of: item, side: 2560, in: vault) }

    func video(of item: LockedItem) -> LockedVideo? { LockedVideo(item: item, vault: vault) }

    /// Called when Locked closes.
    func forgetPictures() {
        pictures.removeAllObjects()
        pictureRound += 1
    }
}

/// What to tell the user after locking.
struct LockResult: Equatable {
    let lockedIDs: [String]
    let message: String?
    /// The message needs an answer, because something didn't work.
    let isProblem: Bool

    init(outcome: LockOutcome, total: Int) {
        lockedIDs = outcome.locked
        let done = outcome.locked.count
        var lines: [String] = []
        if done > 0 {
            lines.append(done == total ? "Locked. Photos keeps the original in Recently Deleted until you clear it there."
                : "Locked \(done) of \(total). Photos keeps the originals in Recently Deleted until you clear them there.")
        }
        if outcome.refused, done == 0 { lines.append("Not locked. Your original stays in Photos.") }
        if outcome.unclear > 0 {
            lines.append("iOS didn’t confirm that \(LockedStore.count(outcome.unclear)) left Photos, so nothing was removed. Try again.")
        }
        if let error = outcome.errors.first?.errorDescription {
            lines.append(total == 1 ? error : "Couldn’t lock \(LockedStore.count(outcome.errors.count)). \(error)")
        }
        message = lines.isEmpty ? nil : lines.joined(separator: "\n")
        isProblem = outcome.unclear > 0 || !outcome.errors.isEmpty
    }
}

/// Gives a move time to finish when the user leaves MyRoll, and keeps the screen on meanwhile.
@MainActor
private final class StayAwake {
    private var background = UIBackgroundTaskIdentifier.invalid

    init() {
        UIApplication.shared.isIdleTimerDisabled = true
        background = UIApplication.shared.beginBackgroundTask(withName: "Locked") { [weak self] in
            MainActor.assumeIsolated { self?.endBackground() }
        }
    }

    func end() {
        UIApplication.shared.isIdleTimerDisabled = false
        endBackground()
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }
}

/// Decodes locked pictures one after another, so a grid of large photos doesn't fill the memory.
private actor LockedPictures {
    func picture(of item: LockedItem, side: Int, in vault: LockedVault) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        if item.isVideo {
            guard let video = LockedVideo(item: item, vault: vault) else { return nil }
            let generator = AVAssetImageGenerator(asset: video.asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: side, height: side)
            return (try? await generator.image(at: .zero).image).map { UIImage(cgImage: $0) }
        }
        guard let part = item.mainPart, let data = try? vault.open(part, of: item).readAll(),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

/// A locked video that decrypts while it plays. Nothing readable is written to the disk.
final class LockedVideo: @unchecked Sendable {
    private static var loaderKey: UInt8 = 0
    let asset: AVURLAsset

    init?(item: LockedItem, vault: LockedVault) {
        guard let part = item.mainPart, let reader = try? vault.open(part, of: item) else { return nil }
        let ending = (part.name as NSString).pathExtension
        guard let url = URL(string: "myroll-locked://item/\(item.id).\(ending.isEmpty ? "mov" : ending)") else { return nil }
        let loader = Loader(reader: reader, type: part.uti)
        asset = AVURLAsset(url: url)
        asset.resourceLoader.setDelegate(loader, queue: loader.queue)
        // iOS only holds the loader weakly, so the video keeps it for as long as it lives.
        objc_setAssociatedObject(asset, &Self.loaderKey, loader, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private final class Loader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
        let queue = DispatchQueue(label: "com.myroll.locked-video", qos: .userInitiated)
        private let reader: LockedFileReader
        private let type: String

        init(reader: LockedFileReader, type: String) {
            self.reader = reader
            self.type = type
        }

        func resourceLoader(
            _ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
        ) -> Bool {
            if let info = loadingRequest.contentInformationRequest {
                info.contentType = type
                info.contentLength = reader.size
                info.isByteRangeAccessSupported = true
            }
            serve(loadingRequest)
            return true
        }

        /// One piece at a time, so the player can cancel in between.
        private func serve(_ request: AVAssetResourceLoadingRequest) {
            guard !request.isCancelled, !request.isFinished else { return }
            guard let wanted = request.dataRequest else { return request.finishLoading() }
            let end = wanted.requestsAllDataToEndOfResource ? reader.size
                : min(reader.size, wanted.requestedOffset + Int64(wanted.requestedLength))
            let position = wanted.currentOffset
            guard position < end else { return request.finishLoading() }
            do {
                wanted.respond(with: try reader.read(offset: position, length: Int(min(Int64(LockedFile.pieceSize), end - position))))
                queue.async { self.serve(request) }
            } catch {
                request.finishLoading(with: error)
            }
        }
    }
}
