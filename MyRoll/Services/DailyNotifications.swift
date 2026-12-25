import Foundation
import Observation
import Photos
import UIKit
import UserNotifications

/// At most one local notification a day at 8 PM, made on this iPhone from the user's own library.
/// Nothing is sent from a server. Android equivalent: `DailyNotifications`.
@MainActor
@Observable
final class DailyNotifications {
    private static let modeKey = "notificationMode"

    private(set) var mode: NotificationMode
    /// iOS lets MyRoll notify. Asked only when the user turns notifications on.
    private(set) var isAllowed = false

    private let defaults: UserDefaults
    /// What iOS has been given since MyRoll opened, so the same days aren't prepared twice.
    @ObservationIgnored private var scheduled: [PlannedNotification]?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = defaults.string(forKey: Self.modeKey).flatMap(NotificationMode.init(rawValue:)) ?? .daily
    }

    var isOn: Bool { mode != .off && isAllowed }

    // MARK: Setting

    func refreshPermission() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        isAllowed = status == .authorized || status == .provisional || status == .ephemeral
    }

    func turnOn() async {
        choose(.daily)
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            await refreshPermission()
        } else {
            await refreshPermission()
            // iOS asks only once. After a no, it can be changed only in Settings.
            if !isAllowed, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                await UIApplication.shared.open(url)
            }
        }
    }

    func choose(_ mode: NotificationMode) {
        self.mode = mode
        defaults.set(mode.rawValue, forKey: Self.modeKey)
        if mode == .off { cancelAll() }
    }

    private func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        scheduled = []
    }

    // MARK: Scheduling

    /// Prepares the coming days again if anything changed. Runs one at a time.
    func refresh(_ library: PhotoLibrary, isPro: Bool) async {
        let previous = work
        let next = Task {
            await previous?.value
            await self.schedule(library, isPro: isPro)
        }
        work = next
        await next.value
    }

    private func schedule(_ library: PhotoLibrary, isPro: Bool) async {
        await refreshPermission()
        guard isOn, library.canRead else {
            if scheduled != [] { cancelAll() }
            return
        }
        guard library.hasLoaded else { return }
        let now = Date()
        let plan = await makePlan(library, isPro: isPro).value.upcoming(from: now)
        guard plan != scheduled else { return }

        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(PlannedNotification.idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        // Until every day is added again, nothing counts as scheduled.
        scheduled = nil
        setCategories(for: plan)
        for notification in plan {
            // The user may turn notifications off, or trash the photo, while this is running.
            guard isOn else { return cancelAll() }
            if let id = notification.photoID, library.isTrashed(id) { return }
            var time = DateComponents(year: notification.year, month: notification.month, day: notification.day)
            time.calendar = Calendar(identifier: .gregorian)
            time.hour = NotificationPlan.hour
            time.minute = 0
            await add(notification, id: notification.id, trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: false), library)
        }
        guard isOn else { return cancelAll() }
        scheduled = plan
    }

    /// Test builds only: sends today's notification after a moment, so the iPhone can be locked first.
    /// False when there is nothing to send today.
    func sendTest(_ library: PhotoLibrary, isPro: Bool) async -> Bool {
        guard ProStore.hasTestSwitch, let notification = await makePlan(library, isPro: isPro).value.message(on: Date()) else { return false }
        setCategories(for: (scheduled ?? []) + [notification])
        await add(notification, id: "test", trigger: UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false), library)
        return true
    }

    private func makePlan(_ library: PhotoLibrary, isPro: Bool) -> Task<NotificationPlan, Never> {
        let source = Source(items: library.items)
        let mode = self.mode
        return Task.detached(priority: .utility) {
            let entries = source.items.map {
                HomeEntry(id: $0.id, date: $0.date, isVideo: $0.isVideo, isScreenshot: $0.asset.mediaSubtypes.contains(.photoScreenshot))
            }
            return NotificationPlan(entries, mode: mode, isPro: isPro)
        }
    }

    /// PHAsset can be read from any thread, but Swift doesn't know that.
    private struct Source: @unchecked Sendable {
        let items: [MediaItem]
    }

    /// iOS shows a category's own text on the lock screen while previews are hidden.
    private func setCategories(for plan: [PlannedNotification]) {
        var texts: [String: String] = [:]
        for notification in plan { texts[notification.category] = notification.hiddenText }
        UNUserNotificationCenter.current().setNotificationCategories(Set(texts.map { id, text in
            UNNotificationCategory(identifier: id, actions: [], intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: text, options: [])
        }))
    }

    private func add(_ notification: PlannedNotification, id: String, trigger: UNNotificationTrigger, _ library: PhotoLibrary) async {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.categoryIdentifier = notification.category
        content.threadIdentifier = "daily"
        var file: URL?
        if let photoID = notification.photoID, let asset = library.itemsByID[photoID]?.asset {
            file = await Self.pictureFile(of: asset)
            if let file, let picture = try? UNNotificationAttachment(identifier: "photo", url: file, options: nil) {
                content.attachments = [picture]
            }
        }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        // iOS has moved the picture to its own storage by now. This removes it if that failed.
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    private nonisolated static func pictureFile(of asset: PHAsset) async -> URL? {
        guard let image = await SmallPhoto.load(asset, size: CGSize(width: 720, height: 720), crops: false),
              let data = image.jpegData(compressionQuality: 0.8) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        return (try? data.write(to: url)) == nil ? nil : url
    }
}
