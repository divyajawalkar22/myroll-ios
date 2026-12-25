import Photos
import UIKit

/// One photo picked for a widget. `image` is nil only in the sample shown while choosing a widget.
struct WidgetPhoto {
    let image: UIImage?
    /// A year or a month, shown in the corner of a tile.
    let tag: String
    let link: WidgetLink?
}

struct MemoryContent {
    let photo: WidgetPhoto
    let label: String
    let title: String
}

struct TodayContent {
    let count: Int
    /// Nil when there is nothing new, so the tap just opens MyRoll.
    let link: WidgetLink?
}

struct OnThisDayContent {
    let title: String
    let photos: [WidgetPhoto]
}

/// Small, direct reads for the widgets. Nothing read here is saved or leaves the iPhone.
/// Every function answers nil without photo access, or when the list of trashed items can't be read:
/// a photo the user put in Trash must never show up on the Home Screen.
/// Android equivalent: `WidgetMediaReader`.
enum WidgetReader {
    private static let memorySize = CGSize(width: 520, height: 520)
    private static let wideTile = CGSize(width: 520, height: 400)
    private static let smallTile = CGSize(width: 260, height: 400)

    private static var hiddenIDs: Set<String>? {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return nil }
        return AppGroup.trashedIDs()
    }

    // MARK: Widgets

    static func memory(on day: Date) async -> MemoryContent? {
        guard let hidden = hiddenIDs else { return nil }
        let rules = WidgetRules(today: day)
        // Tries a few, in case a photo can't be read.
        for item in rules.shuffled(await sameDay(rules, hidden: hidden)).prefix(4) {
            if let content = await memory(item, label: rules.anniversaryLabel(item.date), rules: rules) { return content }
        }
        guard let old = await PhotoReader.read({ olderItem(rules, hidden: hidden) }) else { return nil }
        return await memory(old, label: rules.monthLabel(old.date), rules: rules)
    }

    static func today(on day: Date) async -> TodayContent? {
        guard let hidden = hiddenIDs else { return nil }
        let rules = WidgetRules(today: day)
        let count = await PhotoReader.read {
            let options = PHFetchOptions()
            options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "mediaType == %d || mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue),
                taken(in: [rules.dayRange]),
            ])
            var count = 0
            PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
                if !hidden.contains(asset.localIdentifier) { count += 1 }
            }
            return count
        }
        return TodayContent(count: count, link: count > 0 ? WidgetLink(kind: .today, day: day) : nil)
    }

    static func onThisDay(on day: Date) async -> OnThisDayContent? {
        guard let hidden = hiddenIDs else { return nil }
        let rules = WidgetRules(today: day)
        let years = await photos(from: rules.years(await sameDay(rules, hidden: hidden)))
        if !years.isEmpty { return OnThisDayContent(title: "ON THIS DAY", photos: years) }
        let recent = await PhotoReader.read { items(in: fetch(nil, limit: 400), hidden: hidden) }
        let months = await photos(from: rules.months(recent))
        return months.isEmpty ? nil : OnThisDayContent(title: "RECENT", photos: months)
    }

    // MARK: Pictures

    private static func memory(_ item: WidgetRules.Item, label: String, rules: WidgetRules) async -> MemoryContent? {
        guard let asset = await findAsset(item.id), let image = await SmallPhoto.load(asset, size: memorySize) else { return nil }
        let album = await PhotoReader.read { PhotoReader.albumName(of: asset) }
        let link = WidgetLink(kind: .memory, day: item.date, photoID: item.id)
        return MemoryContent(photo: WidgetPhoto(image: image, tag: "", link: link), label: label, title: rules.title(album: album, item.date))
    }

    /// One photo from each of the first three groups that have one that can be read.
    private static func photos(from groups: [WidgetRules.Group]) async -> [WidgetPhoto] {
        var result: [WidgetPhoto] = []
        for group in groups where result.count < 3 {
            for item in group.items.prefix(3) {
                guard let asset = await findAsset(item.id),
                      let image = await SmallPhoto.load(asset, size: result.isEmpty ? wideTile : smallTile) else { continue }
                result.append(WidgetPhoto(image: image, tag: group.tag, link: WidgetLink(kind: .onThisDay, day: item.date, photoID: item.id)))
                break
            }
        }
        return result
    }

    private static func findAsset(_ id: String) async -> PHAsset? {
        await PhotoReader.read { PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject }
    }

    // MARK: Photos library. Only call these inside `PhotoReader.read`.

    private static func sameDay(_ rules: WidgetRules, hidden: Set<String>) async -> [WidgetRules.Item] {
        await PhotoReader.read { items(in: fetch(taken(in: rules.pastRanges), limit: 300), hidden: hidden) }
    }

    private static func fetch(_ predicate: NSPredicate?, limit: Int) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.predicate = predicate
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        // Zero means no limit.
        options.fetchLimit = limit
        return PHAsset.fetchAssets(with: .image, options: options)
    }

    private static func taken(in ranges: [DateInterval]) -> NSPredicate {
        NSCompoundPredicate(orPredicateWithSubpredicates: ranges.map {
            NSPredicate(format: "creationDate >= %@ AND creationDate < %@", $0.start as NSDate, $0.end as NSDate)
        })
    }

    /// Nil for trashed items and screenshots.
    private static func visibleItem(_ asset: PHAsset, hidden: Set<String>) -> WidgetRules.Item? {
        guard let date = asset.creationDate, !asset.mediaSubtypes.contains(.photoScreenshot),
              !hidden.contains(asset.localIdentifier) else { return nil }
        return WidgetRules.Item(id: asset.localIdentifier, date: date)
    }

    private static func items(in result: PHFetchResult<PHAsset>, hidden: Set<String>) -> [WidgetRules.Item] {
        var items: [WidgetRules.Item] = []
        result.enumerateObjects { asset, _, _ in
            if let found = visibleItem(asset, hidden: hidden) { items.append(found) }
        }
        return items
    }

    /// A photo older than a month that stays the same all day, or else the oldest one from before today.
    private static func olderItem(_ rules: WidgetRules, hidden: Set<String>) -> WidgetRules.Item? {
        let cutoff = rules.today.addingTimeInterval(-30 * 24 * 60 * 60)
        let old = fetch(NSPredicate(format: "creationDate < %@", cutoff as NSDate), limit: 0)
        if old.count > 0 {
            let start = Int(Shuffle.rank("older", seed: rules.seed) % UInt64(old.count))
            // Steps over trashed items and screenshots. The library is never read as a whole.
            for step in 0..<min(old.count, 2000) {
                if let found = visibleItem(old.object(at: (start + step) % old.count), hidden: hidden) { return found }
            }
        }
        return items(in: fetch(NSPredicate(format: "creationDate < %@", rules.dayRange.start as NSDate), limit: 400), hidden: hidden).last
    }
}
