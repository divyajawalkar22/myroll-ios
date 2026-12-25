import SwiftUI
import UIKit

private enum YouRoute: Hashable {
    case trash, settings, privacy, help, guidelines
}

/// You tab: profile, storage, and the Favorites, Tagged and Trash grids. Android equivalent: `YouTabContent`.
struct YouView: View {
    private enum Shelf: Int, CaseIterable {
        case favorites, tagged, trash

        var title: String {
            switch self {
            case .favorites: return "Favorites"
            case .tagged: return "Tagged"
            case .trash: return "Trash"
            }
        }
    }

    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(AppRouter.self) private var router
    @Environment(ProStore.self) private var pro
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("profileName") private var profileName = ""
    @State private var shelf = Shelf.favorites
    /// New content slides in from the side it was swiped from.
    @State private var slide: CGFloat = 0
    @State private var isEditingProfile = false
    @State private var isViewingAvatar = false
    /// Edit profile opens once the large photo has closed.
    @State private var editsAfterAvatar = false
    @State private var viewer: ViewerRequest?
    @State private var trashItem: MediaItem?
    @State private var path = NavigationPath()

    private var tagged: [MediaItem] { library.items.filter { !metadata.tags(for: $0.id).isEmpty } }

    var body: some View {
        let tagged = self.tagged
        NavigationStack(path: $path) {
            TabScrollView(tab: .you) {
                VStack(spacing: 0) {
                    profile(tagged: tagged.count)
                    StorageBar(items: library.items).padding(.horizontal, 12).padding(.bottom, 8)
                    tabs
                    grid(tagged: tagged).offset(x: slide)
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .simultaneousGesture(swipe)
            .background(Palette.ink)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: YouRoute.self) { route in
                switch route {
                case .trash: MediaLibraryScreen(title: "Trash", items: library.trashedItems, isTrash: true, grouped: false)
                case .settings: SettingsView()
                case .privacy: PrivacyView()
                case .help: HelpView()
                case .guidelines: GuidelinesView()
                }
            }
            .mediaViewer($viewer)
            .fullScreenCover(isPresented: $isEditingProfile) { EditProfileSheet() }
            .sheet(isPresented: $isViewingAvatar) {
                if editsAfterAvatar { isEditingProfile = true }
                editsAfterAvatar = false
            } content: {
                AvatarViewer { editsAfterAvatar = true }
            }
            .fullScreenCover(item: $trashItem) { TrashViewer(startID: $0.id) }
        }
        .tabRoot(.you, path: $path)
    }

    /// Sideways moves between the three grids. From the right edge it opens Settings.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .global).onEnded { value in
            let width = value.translation.width
            guard abs(width) > 60, abs(width) > abs(value.translation.height) * 1.5 else { return }
            let screen = UIApplication.shared.topViewController?.view.bounds.width ?? 0
            if width < 0, screen > 0, value.startLocation.x > screen - 28 {
                path.append(YouRoute.settings)
            } else if let next = Shelf(rawValue: shelf.rawValue + (width < 0 ? 1 : -1)) {
                select(next)
            }
        }
    }

    private func select(_ next: Shelf) {
        guard next != shelf else { return }
        let direction: CGFloat = next.rawValue > shelf.rawValue ? 1 : -1
        shelf = next
        guard !reduceMotion else { return }
        slide = direction * 120
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { slide = 0 }
    }

    // MARK: Profile

    private func profile(tagged: Int) -> some View {
        let videos = library.items.filter(\.isVideo).count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button { if metadata.avatarID == nil { isEditingProfile = true } else { isViewingAvatar = true } } label: {
                    ProfileAvatar(size: 76)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(metadata.avatarID == nil ? "Add a profile photo" : "See profile photo")
                HStack {
                    stat((library.items.count - videos).formatted(), "Photos")
                    stat(videos.formatted(), "Videos")
                    stat(library.canUseAlbums ? library.userAlbums.count.formatted() : "–", "Albums")
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 8)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(profileName.isEmpty ? "Your space" : profileName).scaledFont(15, weight: .bold)
                    Text("\(library.favorites.count.formatted()) favorites · \(tagged.formatted()) tagged")
                        .scaledFont(13)
                        .foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                Spacer()
                NavigationLink(value: YouRoute.settings) {
                    Image(systemName: "gearshape.fill").scaledFont(19).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
                .padding(.trailing, -10)
            }

            HStack(spacing: 6) {
                Button("Edit profile") { isEditingProfile = true }
                Button("Media access") {
                    if library.access == .limited { library.presentLimitedPicker() } else { UIApplication.shared.openAppSettings() }
                }
            }
            .buttonStyle(ProfileButtonStyle())
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .foregroundStyle(Palette.softWhite)
        .padding(.horizontal, 16)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 1) {
            Text(value).scaledFont(18, weight: .heavy).minimumScaleFactor(0.6)
            Text(label).scaledFont(13).opacity(0.85)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Favorites, Tagged, Trash

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(Shelf.allCases, id: \.self) { tab in
                let isSelected = tab == shelf
                Button { select(tab) } label: {
                    VStack(spacing: 0) {
                        HStack(spacing: 5) {
                            Image(systemName: icon(of: tab)).font(.system(size: 20)).frame(height: 24)
                            if tab == .trash, !library.trashedItems.isEmpty {
                                Text(library.trashedItems.count.formatted()).scaledFont(13, weight: .semibold)
                            }
                        }
                        .foregroundStyle(isSelected ? Palette.softWhite : Palette.muted)
                        .padding(.vertical, 12)
                        Rectangle().fill(isSelected ? Palette.softWhite : .clear).frame(height: 1.5).padding(.horizontal, 32)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityIdentifier("you-\(tab.title.lowercased())")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .overlay(alignment: .bottom) { Palette.panelRaised.frame(height: 1).offset(y: 1) }
    }

    private func icon(of tab: Shelf) -> String {
        switch tab {
        case .favorites: return shelf == .favorites ? "heart.fill" : "heart"
        case .tagged: return "tag"
        case .trash: return "trash"
        }
    }

    @ViewBuilder
    private func grid(tagged: [MediaItem]) -> some View {
        switch shelf {
        case .favorites:
            let items = library.favorites
            if items.isEmpty {
                empty("No favorites yet", "Tap the heart while sorting to keep a favorite close.")
            } else {
                thumbnails(items) { viewer = ViewerRequest(items: items, startID: $0.id, title: "Favorites") }
            }
        case .tagged:
            if tagged.isEmpty {
                empty("No tags yet", "Tap the tag button while sorting to label a photo.")
            } else {
                thumbnails(tagged) { item in pro.run(.tags) { viewer = ViewerRequest(items: tagged, startID: item.id, title: "Tagged") } }
            }
        case .trash:
            let items = library.trashedItems
            if items.isEmpty {
                empty("Trash is empty", "Items you swipe left will appear here.")
            } else {
                HStack {
                    Text("Tap to restore").scaledFont(12).foregroundStyle(Palette.muted)
                    Spacer()
                    NavigationLink(value: YouRoute.trash) {
                        Text("Select").scaledFont(13, weight: .semibold).foregroundStyle(Palette.softWhite).frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, 16)
                thumbnails(items) { trashItem = $0 }
            }
        }
    }

    private func empty(_ title: String, _ message: String) -> some View {
        EmptyState(icon: "heart.fill", title: title, message: message).frame(minHeight: 260)
    }

    private func thumbnails(_ items: [MediaItem], onOpen: @escaping (MediaItem) -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
            ForEach(items) { item in
                Button { onOpen(item) } label: { PlainThumbnail(item: item) }.buttonStyle(.plain)
            }
        }
        .padding(.top, 2)
    }
}

/// How much space photos and videos take, on one line. Shows counts until every size is known.
/// Android equivalent: `StorageCard`.
private struct StorageBar: View {
    let items: [MediaItem]

    @Environment(PhotoLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    /// Bytes of photos and of videos.
    @State private var bytes: (photos: Int64, videos: Int64)?

    var body: some View {
        let videoCount = items.filter(\.isVideo).count
        let photos = bytes.map { Double($0.photos) } ?? Double(items.count - videoCount)
        let videos = bytes.map { Double($0.videos) } ?? Double(videoCount)
        let share = photos + videos > 0 ? min(max(photos / (photos + videos), 0.04), 0.96) : 0.5
        HStack(spacing: 10) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    Palette.lime.frame(width: max(0, (geo.size.width - 2) * share))
                    Palette.statsVideo
                }
            }
            .frame(minWidth: 60)
            .frame(height: 6)
            .clipShape(Capsule())
            legend("Photos", bytes.map { Formatting.storageSize($0.photos) } ?? (items.count - videoCount).formatted(), Palette.lime)
            legend("Videos", bytes.map { Formatting.storageSize($0.videos) } ?? videoCount.formatted(), Palette.statsVideo)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 14))
        // Reading sizes takes a while in a large library, so it waits until You is open.
        .task(id: router.selectedTab == .you ? library.revision : -1) {
            guard router.selectedTab == .you else { return }
            await library.sizes.load(library.allItems)
            guard !Task.isCancelled else { return }
            var sum: (photos: Int64, videos: Int64) = (0, 0)
            for item in items {
                let size = library.sizes.bytes(of: item) ?? 0
                if item.isVideo { sum.videos += size } else { sum.photos += size }
            }
            bytes = sum
        }
    }

    private func legend(_ name: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name).foregroundStyle(Palette.muted)
            Text(value).fontWeight(.semibold).foregroundStyle(Palette.softWhite)
        }
        .scaledFont(12)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        // Takes the space it needs before the bar does.
        .layoutPriority(1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Settings pages

struct SettingsView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(ProStore.self) private var pro
    @AppStorage(OnboardingFlow.seenKey) private var hasSeenOnboarding = true

    private var accessLabel: String {
        switch library.access {
        case .full: return "All photos"
        case .limited: return "Selected photos"
        case .denied: return "Off"
        case .restricted: return "Blocked on this iPhone"
        case .notDetermined: return "Not asked"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Make MyRoll work the way you need.")
                    .scaledFont(13)
                    .foregroundStyle(Palette.muted)
                    .padding(.bottom, 6)
                NotificationSetting()
                SettingsRow(icon: "star.fill", title: "MyRoll Pro", subtitle: pro.isPro ? "Unlocked. Thank you!" : "Unlock everything. Pay once.") {
                    if !pro.isPro { pro.open(.page) }
                }
                if ProStore.hasTestSwitch {
                    Toggle(isOn: Binding(get: { pro.isTestPro }, set: { pro.setTestPro($0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Pro (test build)").scaledFont(14, weight: .semibold)
                            Text("Turn Pro on or off to check both. Not in the store app.").scaledFont(11).foregroundStyle(Palette.muted)
                        }
                    }
                    .tint(Palette.lime)
                    .padding(16)
                    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 17))
                }
                SettingsRow(icon: "photo.on.rectangle", title: "Photo access", subtitle: accessLabel) {
                    if library.access == .limited {
                        library.presentLimitedPicker()
                    } else {
                        UIApplication.shared.openAppSettings()
                    }
                }
                if library.access == .limited {
                    SettingsRow(icon: "photo.stack", title: "Give access to all photos", subtitle: "Opens Settings") {
                        UIApplication.shared.openAppSettings()
                    }
                }
                SettingsRow(icon: "sparkles", title: "Show the quick guide again", subtitle: "See how sorting works") {
                    hasSeenOnboarding = false
                }
                NavigationLink(value: YouRoute.privacy) { SettingsRowLabel(icon: "lock.shield", title: "Privacy & Safety", subtitle: "Read the MyRoll privacy policy") }
                NavigationLink(value: YouRoute.help) { SettingsRowLabel(icon: "questionmark.circle", title: "Help", subtitle: "Contact us and follow MyRoll") }
                NavigationLink(value: YouRoute.guidelines) { SettingsRowLabel(icon: "hand.draw", title: "Guidelines", subtitle: "Learn the gestures and media actions") }
            }
            .padding(16)
        }
        .background(Palette.ink)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SettingsRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { SettingsRowLabel(icon: icon, title: title, subtitle: subtitle) }
            .buttonStyle(.plain)
    }
}

private struct SettingsRowLabel: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Palette.lime).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).scaledFont(14, weight: .semibold).foregroundStyle(Palette.softWhite)
                Text(subtitle).scaledFont(11).foregroundStyle(Palette.muted)
            }
            Spacer()
            Image(systemName: "chevron.right").scaledFont(12).foregroundStyle(Palette.muted)
        }
        .scaledFont(15)
        .padding(16)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 17))
        .contentShape(Rectangle())
    }
}

struct HelpView: View {
    @Environment(\.openURL) private var openURL

    private struct SocialLink: Identifiable {
        let title: String
        let detail: String
        let url: String
        var id: String { title }
    }

    private let links = [
        SocialLink(title: "Instagram", detail: "@myroll.app", url: "https://www.instagram.com/myroll.app"),
        SocialLink(title: "X", detail: "@myrollapp", url: "https://x.com/myrollapp"),
        SocialLink(title: "LinkedIn", detail: "MyRoll", url: "https://www.linkedin.com/company/myroll/"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Contact us")
                SettingsRow(icon: "envelope", title: "Email MyRoll support", subtitle: "divyajawalkarpc@gmail.com") {
                    if let url = URL(string: "mailto:divyajawalkarpc@gmail.com") { openURL(url) }
                }
                SectionLabel(text: "Follow MyRoll").padding(.top, 10)
                ForEach(links) { link in
                    SettingsRow(icon: "link", title: link.title, subtitle: link.detail) {
                        if let url = URL(string: link.url) { openURL(url) }
                    }
                }
            }
            .padding(16)
        }
        .background(Palette.ink)
        .navigationTitle("Help")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct GuidelinesView: View {
    private struct Row: Identifiable {
        let title: String
        let detail: String
        var id: String { title }
    }

    private let rows: [Row] = [
        Row(title: "Swipe up", detail: "Go to the next photo or video."),
        Row(title: "Swipe down", detail: "Go back to the previous photo or video."),
        Row(title: "Swipe left", detail: "Move an item to Trash. Restore it later from You › Trash."),
        Row(title: "Tap the heart", detail: "Add or remove an item from your iPhone's Favorites."),
        Row(title: "Press and hold Move", detail: "Slide to a recent album, or release on All to choose from every album."),
        Row(title: "Add a tag", detail: "Save a private label on this iPhone, then find it in Search."),
        Row(title: "Pinch or double-tap", detail: "Zoom into a photo."),
        Row(title: "Swipe right from the left edge", detail: "Go back from a photo you opened from Home, Search, Albums or You."),
        Row(title: "Long-press in a grid", detail: "Select several items to share, move or trash them."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.title).scaledFont(15, weight: .semibold)
                        Text(row.detail).scaledFont(13).foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 15))
                }
            }
            .padding(16)
        }
        .background(Palette.ink)
        .navigationTitle("Guidelines")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PrivacyView: View {
    private struct Part {
        let title: String
        let text: String
        init(_ title: String, _ text: String) { self.title = title; self.text = text }
    }

    /// In short, what `docs/app-store/PRIVACY-POLICY-IPHONE.md` says. Keep the two in step.
    private static let parts = [
        Part("In short", "MyRoll does not collect your data. Your photos, videos, albums and tags are never sent to us. There is no MyRoll account, no server, no ads and no tracking."),
        Part("Your photos and videos", "MyRoll uses the photo access you give it to show, sort, edit and organize your library. Favorites, albums and edits are saved in Apple Photos. Tags, album order, covers, your profile and the Trash list stay in the app. Clean up suggestions are worked out on your iPhone, and nothing is deleted by itself. If you share an item, iOS gives it to the app you choose."),
        Part("Camera and microphone", "The camera is used only while MyRoll Camera is open. The microphone is used only to record sound in your videos. What you take is saved to Apple Photos."),
        Part("Locked album", "Locked keeps an encrypted copy inside MyRoll, then removes the original from Photos after you confirm. Photos keeps the original in Recently Deleted until you clear it there. iOS checks Face ID, Touch ID or your passcode; MyRoll never sees them. Deleting MyRoll deletes locked photos, and a new iPhone can open them only if the backup carried the key, so unlock them first."),
        Part("Widgets and notifications", "Widgets and notifications are made on your iPhone from your own library. Notifications are off until you turn them on."),
        Part("MyRoll Pro", "Pro is a one-time purchase through Apple, which handles the payment. MyRoll only asks Apple, on your iPhone, whether you own it."),
        Part("Questions", "MyRoll is developed by Divya Jawalkar. For privacy questions, contact divyajawalkarpc@gmail.com."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Updated 25 December 2026").scaledFont(12).foregroundStyle(Palette.muted)
                ForEach(Self.parts, id: \.title) { part in
                    Text(part.title).scaledFont(17, weight: .semibold).accessibilityAddTraits(.isHeader)
                    Text(part.text).foregroundStyle(Palette.muted)
                }
                Link("Read the full privacy policy", destination: URL(string: "https://myroll.in/privacy")!)
                    .foregroundStyle(Palette.lime)
            }
            .scaledFont(14)
            .padding(20)
        }
        .background(Palette.ink)
        .navigationTitle("Privacy & Safety")
        .navigationBarTitleDisplayMode(.inline)
    }
}
