import Foundation

/// MyRoll's own camera tools, which a phone's camera doesn't have.
/// Taking and saving photos and videos is never in this list: Apple's rule 4.10 bans charging for that.
enum CameraTool: CaseIterable, Sendable {
    /// Shutter speed and ISO.
    case manual
    /// Temperature and tone.
    case look
    /// The orange date.
    case stamp
    case frameLines

    /// The one place that decides which tools need MyRoll Pro. Empty means everything is free, as on Android.
    /// To sell one, add it here, for example `[.manual, .stamp]`.
    static let needingPro: Set<CameraTool> = []
}

extension CameraSettings {
    /// These settings without the tools the user hasn't bought. Saved choices are kept for later.
    func allowed(isPro: Bool, needingPro: Set<CameraTool> = CameraTool.needingPro) -> CameraSettings {
        guard !isPro else { return self }
        var allowed = self
        if needingPro.contains(.manual) { allowed.shutter = 0; allowed.iso = 0 }
        if needingPro.contains(.look) { allowed.temperature = 0; allowed.tint = 0 }
        if needingPro.contains(.stamp) { allowed.dateStamp = false }
        if needingPro.contains(.frameLines) { allowed.frameLines = .off }
        return allowed
    }
}

extension ProStore {
    /// Uses a camera tool, or opens the Pro page when the tool needs Pro.
    func use(_ tool: CameraTool, _ action: () -> Void) {
        if isPro || !CameraTool.needingPro.contains(tool) { action() } else { open(.page) }
    }
}
