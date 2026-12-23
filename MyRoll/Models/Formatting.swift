import Foundation

/// Pure helpers ported from the Android app. Kept free of PhotoKit so they can be unit tested.
enum Formatting {
    /// Same output as Android `formatStorageSize` (1024-based units, one decimal).
    static func storageSize(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 B" }
        let kb = Double(bytes) / 1024
        let mb = kb / 1024
        let gb = mb / 1024
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        if mb >= 1 { return String(format: "%.1f MB", mb) }
        if kb >= 1 { return String(format: "%.1f KB", kb) }
        return "\(bytes) B"
    }

    /// "m:ss", or "h:mm:ss" from an hour, like Android `formatPlaybackTime`.
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
