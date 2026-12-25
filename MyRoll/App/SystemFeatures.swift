import SwiftUI
import UIKit
import UserNotifications
import WidgetKit

extension View {
    /// Connects MyRoll to its widgets, the daily notification and items shared from other apps. Put it on the root view.
    func systemFeatures() -> some View { modifier(SystemFeatures()) }
}

private struct SystemFeatures: ViewModifier {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(AppRouter.self) private var router
    @Environment(ProStore.self) private var pro
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var notifications = DailyNotifications()
    /// Items shared into MyRoll without Pro, while the user decides about it.
    @State private var sharedIDs: [String] = []
    @State private var isChoosingAlbum = false

    private var inbox: SharedInbox { SharedInbox(defaults: AppGroup.defaults) }
    private var isReady: Bool { library.hasLoaded && hasSeenOnboarding }

    func body(content: Content) -> some View {
        content
            .environment(notifications)
            .onOpenURL { url in
                if let link = WidgetLink(url) { router.widgetLink = link }
            }
            .task(id: "\(router.widgetLink?.url.absoluteString ?? "")|\(isReady)") { await openWidgetLink() }
            .task(id: "\(library.revision)|\(notifications.mode)|\(notifications.isAllowed)|\(pro.isPro)|\(metadata.albumOrder.hashValue)") {
                // Sorting changes something every second. This waits for a pause.
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if !Task.isCancelled { await update() }
            }
            .onChange(of: scenePhase) {
                switch scenePhase {
                case .active:
                    UNUserNotificationCenter.current().removeAllDeliveredNotifications()
                    Task { await notifications.refresh(library, isPro: pro.isPro) }
                case .background:
                    let work = BackgroundWork()
                    Task {
                        await update()
                        work.end()
                    }
                default: break
                }
            }
            .onChange(of: "\(scenePhase == .active)|\(isReady)", initial: true) { offerAlbums() }
            .onChange(of: pro.screen) { if pro.screen == nil { continueOffer() } }
            .sheet(isPresented: $isChoosingAlbum, onDismiss: finishOffer) {
                AlbumPickerSheet { album in
                    let items = sharedIDs.compactMap { library.itemsByID[$0] }
                    Task { _ = try? await library.move(items, from: nil, to: album) }
                }
            }
    }

    /// Widgets and notifications follow whatever changed in the library.
    private func update() async {
        if let shared = AppGroup.defaults {
            shared.set(pro.isPro, forKey: AppGroup.Keys.isPro)
            // An empty list can also mean that the library hasn't been read yet.
            if library.hasLoaded { shared.set(metadata.ordered(library.userAlbums).map(\.id), forKey: AppGroup.Keys.albumOrder) }
        }
        WidgetCenter.shared.reloadAllTimelines()
        await notifications.refresh(library, isPro: pro.isPro)
    }

    // MARK: Widget taps

    /// Same places as Android: Today opens in Sort, a photo opens in the viewer over its day.
    private func openWidgetLink() async {
        guard let link = router.widgetLink else { return }
        guard library.canRead else {
            router.widgetLink = nil
            return
        }
        guard isReady else { return }
        // A viewer left open closes by itself. Anything else, such as an edit that isn't saved, is left to the user.
        router.closesViewer += 1
        var waits = 0
        while UIApplication.shared.topViewController?.presentingViewController != nil {
            // After half a minute the tap is forgotten, so MyRoll never jumps away long after it.
            waits += 1
            if waits > 100 {
                router.widgetLink = nil
                return
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
        }
        router.widgetLink = nil
        pro.run(.memories) {
            if link.kind == .today {
                router.selectedTab = .sort
                router.sortRequest = .day(link.day)
            } else {
                // Leaving Sort would show its recap, and iOS can't open that and the photo at once.
                _ = router.sortSession.takeRecap(in: library)
                router.selectedTab = .home
                router.homeRequest = link
            }
        }
    }

    // MARK: Items shared without Pro

    /// Sharing into albums is Pro. The items are already safe in Photos, so this only offers to put them in an album.
    private func offerAlbums() {
        guard scenePhase == .active, isReady, router.widgetLink == nil, sharedIDs.isEmpty, !inbox.ids.isEmpty else { return }
        // Something is still open, such as an editor. It can wait until MyRoll opens again.
        guard UIApplication.shared.topViewController?.presentingViewController == nil else { return }
        guard library.canUseAlbums else { return inbox.remove(inbox.ids) }
        sharedIDs = inbox.ids
        if pro.isPro { isChoosingAlbum = true } else { pro.open(.lock(.albums)) }
    }

    /// The Pro screens have closed: go on after buying, or let it go.
    private func continueOffer() {
        guard !sharedIDs.isEmpty, !isChoosingAlbum else { return }
        if pro.isPro { isChoosingAlbum = true } else { finishOffer() }
    }

    private func finishOffer() {
        inbox.remove(sharedIDs)
        sharedIDs = []
    }
}

/// Asks iOS for a few more seconds after MyRoll leaves the screen.
@MainActor
private final class BackgroundWork {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
