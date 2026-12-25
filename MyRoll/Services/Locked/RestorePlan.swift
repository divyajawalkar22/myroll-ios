import Photos

/// How a locked item goes back into Photos. Works on Apple's numbers for the files of one item
/// (`PHAssetResourceType`): the original, its edited version, the moving part of a Live Photo, RAW and so on.
enum RestorePlan {
    /// One saved file, and what it becomes in Photos.
    struct Piece: Codable, Hashable, Sendable {
        let from: Int
        let to: Int
    }

    private static let originals = [PHAssetResourceType.photo, .video, .audio, .alternatePhoto, .pairedVideo].map(\.rawValue)
    private static let edits = [
        Piece(from: PHAssetResourceType.fullSizePhoto.rawValue, to: PHAssetResourceType.photo.rawValue),
        Piece(from: PHAssetResourceType.fullSizeVideo.rawValue, to: PHAssetResourceType.video.rawValue),
        Piece(from: PHAssetResourceType.fullSizePairedVideo.rawValue, to: PHAssetResourceType.pairedVideo.rawValue),
    ]
    /// Working files Photos makes for itself. 19 is `photoProxy`.
    private static let helpers = [PHAssetResourceType.adjustmentBasePhoto, .adjustmentBasePairedVideo, .adjustmentBaseVideo].map(\.rawValue) + [19]
    private static let adjustments = PHAssetResourceType.adjustmentData.rawValue

    /// Files with pictures or sound in them. The private copy stays until each one is confirmed in Photos.
    /// Kinds MyRoll doesn't know count too.
    static func isEssential(_ type: Int) -> Bool { type != adjustments && !helpers.contains(type) }

    private static func isKnown(_ type: Int) -> Bool {
        !isEssential(type) || originals.contains(type) || edits.contains { $0.from == type }
    }

    /// Everything as one item, so an edit can still be reverted. Nil when Photos doesn't take that combination.
    static func whole(_ types: [Int], supports: ([Int]) -> Bool) -> [Piece]? {
        let choices = [types, types.filter { !helpers.contains($0) }]
        return choices.first(where: supports)?.map { Piece(from: $0, to: $0) }
    }

    /// The way that always works: the original as one item and the edited version as a second one.
    static func separate(_ types: [Int]) -> [[Piece]] {
        let first = types.filter { originals.contains($0) }.map { Piece(from: $0, to: $0) }
        let second = edits.filter { types.contains($0.from) }
        return [first, second].filter { !$0.isEmpty }
    }

    /// Asked before locking: an item that couldn't come back is never locked.
    static func canRestore(_ types: [Int], supports: ([Int]) -> Bool) -> Bool {
        guard types.contains(where: isEssential), Set(types).count == types.count else { return false }
        if whole(types, supports: supports) != nil { return true }
        return types.allSatisfy(isKnown) && separate(types).allSatisfy { group in supports(group.map(\.to)) }
    }

    /// The file people see: the edited version if there is one.
    static func main(_ types: [Int], isVideo: Bool) -> Int? {
        let order: [PHAssetResourceType] = isVideo ? [.fullSizeVideo, .video] : [.fullSizePhoto, .photo, .alternatePhoto]
        return order.map(\.rawValue).first { types.contains($0) }
    }
}
