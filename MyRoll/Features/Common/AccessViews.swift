import SwiftUI
import UIKit

extension UIApplication {
    /// MyRoll's page in the iPhone's Settings app, where photo access can be changed.
    func openAppSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { open(url) }
    }
}

extension EmptyState {
    /// Shown when MyRoll can't see a single photo or video.
    static func noMedia(in library: PhotoLibrary) -> EmptyState {
        if library.access == .limited {
            return EmptyState(
                icon: "photo.on.rectangle",
                title: "No chosen photos or videos",
                message: "MyRoll can see only the items you chose. Choose more to sort them here.",
                actionTitle: "Choose more photos and videos"
            ) { library.presentLimitedPicker() }
        }
        return EmptyState(
            icon: "photo",
            title: "No media to show",
            message: "Photos and videos you take will show up here.",
            actionTitle: "Refresh gallery"
        ) { library.refresh() }
    }

    /// iOS doesn't let apps see or create albums while they can see only selected photos.
    static var albumsNeedFullAccess: EmptyState {
        EmptyState(
            icon: "rectangle.stack",
            title: "Albums need full access",
            message: "iOS hides your albums while MyRoll can see only selected photos. In Settings, tap Photos, then Full Access.",
            actionTitle: "Open Settings"
        ) { UIApplication.shared.openAppSettings() }
    }
}

/// Says that MyRoll sees only the photos the user chose, and offers to choose more.
/// Shows nothing with full access.
struct LimitedAccessCard: View {
    @Environment(PhotoLibrary.self) private var library

    var body: some View {
        if library.access == .limited, !library.allItems.isEmpty {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Showing selected photos").scaledFont(14, weight: .semibold)
                    Text("MyRoll can see only the items you chose.")
                        .scaledFont(12)
                        .foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 0)
                Button("Choose more") { library.presentLimitedPicker() }
                    .scaledFont(13, weight: .semibold)
                    .foregroundStyle(Palette.lime)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 19))
        }
    }
}

/// Fills a tab when the user went on without giving photo access.
struct PhotoAccessOffView: View {
    var body: some View {
        EmptyState(
            icon: "photo.on.rectangle",
            title: "Photo access is off",
            message: "Turn on Photos for MyRoll in Settings to see your photos and videos here.",
            actionTitle: "Open Settings"
        ) { UIApplication.shared.openAppSettings() }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.ink)
    }
}

/// Shown while a large library is read for the first time.
struct LoadingGalleryView: View {
    var body: some View {
        VStack(spacing: 14) {
            ProgressView().tint(Palette.lime)
            Text("Loading your gallery…").scaledFont(14).foregroundStyle(Palette.muted)
        }
        .accessibilityElement(children: .combine)
    }
}
