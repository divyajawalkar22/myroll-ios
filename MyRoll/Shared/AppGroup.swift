import Foundation

/// The small storage MyRoll shares with its widgets and Share Extension.
/// The app writes only ids and settings here, never photos.
enum AppGroup {
    static let id = "group.com.myroll.gallery"

    enum Keys {
        /// Ids of everything in MyRoll Trash. Missing until the app has opened once.
        static let trashedIDs = "trashedIDs"
        static let isPro = "isPro"
        /// Album ids in the user's own order.
        static let albumOrder = "albumOrder"
        /// Items the Share Extension saved without an album, because the user has no Pro.
        static let savedWithoutAlbum = "savedWithoutAlbum"
    }

    /// Nil when the app was signed without the App Group, which can happen with free test signing.
    /// `UserDefaults(suiteName:)` alone doesn't tell: it answers even when nothing is really shared.
    static let defaults: UserDefaults? = {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil else { return nil }
        return UserDefaults(suiteName: id)
    }()

    /// Nil when it isn't known what is in Trash. Then no photo may be shown.
    static func trashedIDs(in defaults: UserDefaults? = AppGroup.defaults) -> Set<String>? {
        guard let ids = defaults?.stringArray(forKey: Keys.trashedIDs) else { return nil }
        return Set(ids)
    }
}
