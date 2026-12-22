import SwiftUI
import UIKit

private enum YouRoute: Hashable {
    case favorites, trash, settings, privacy, help, guidelines
}

/// You tab. Android equivalent: `YouTabContent`.
struct YouView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @AppStorage("profileName") private var profileName = ""
    @AppStorage("youShowsTrash") private var showsTrash = false
    @State private var editingName = false
    @State private var nameDraft = ""
    @State private var showAvatarPicker = false
    @State private var viewer: ViewerRequest?
    @State private var trashPreview: MediaItem?
    @State private var noSelection: Set<String> = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    profileHeader
                    HStack(spacing: 8) {
                        StatTile(value: "\(library.items.count)", label: "Items")
                        StatTile(value: "\(library.userAlbums.count)", label: "Albums")
                        StatTile(value: "\(metadata.taggedItemCount)", label: "Tagged")
                    }
                    LibraryBreakdownCard(items: library.items)
                    collectionChips
                    if showsTrash { trashGrid } else { favoritesGrid }
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
            .background(Palette.ink)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: YouRoute.self) { route in
                switch route {
                case .favorites: MediaLibraryScreen(title: "Favorites", items: library.favorites)
                case .trash: MediaLibraryScreen(title: "Trash", items: library.trashedItems, isTrash: true, grouped: false)
                case .settings: SettingsView()
                case .privacy: PrivacyView()
                case .help: HelpView()
                case .guidelines: GuidelinesView()
                }
            }
            .mediaViewer($viewer)
            .alert("Your name", isPresented: $editingName) {
                TextField("Name", text: $nameDraft)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    profileName = String(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
                }
            } message: {
                Text("Used for your greeting on Home. Stored only on this iPhone.")
            }
            .sheet(isPresented: $showAvatarPicker) { AvatarPickerSheet() }
            .sheet(item: $trashPreview) { item in TrashPreviewSheet(item: item) }
        }
    }

    // MARK: Header

    private var profileHeader: some View {
        HStack(spacing: 14) {
            Button { showAvatarPicker = true } label: { avatar }
                .buttonStyle(.plain)
                .accessibilityLabel("Change profile photo")
            VStack(alignment: .leading, spacing: 3) {
                Text(profileName.isEmpty ? "Your space" : profileName).font(.system(size: 22, weight: .semibold)).lineLimit(1)
                Text("\(library.items.count) items in gallery").font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
            Spacer()
            Button {
                nameDraft = profileName
                editingName = true
            } label: {
                Image(systemName: "pencil").frame(width: 36, height: 36).background(Palette.panel, in: Circle())
            }
            .accessibilityLabel("Edit name")
            NavigationLink(value: YouRoute.settings) {
                Image(systemName: "gearshape").frame(width: 36, height: 36).background(Palette.panel, in: Circle())
            }
            .accessibilityLabel("Settings")
        }
        .foregroundStyle(Palette.softWhite)
    }

    private var avatar: some View {
        ZStack {
            if let id = metadata.avatarID, let item = library.itemsByID[id] {
                AssetImage(asset: item.asset, pointSize: CGSize(width: 52, height: 52))
            } else {
                Palette.panelRaised
                Text(String((profileName.isEmpty ? "Y" : profileName).prefix(1)).uppercased())
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(Palette.lime)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(Circle())
    }

    // MARK: Favorites / Trash

    private var collectionChips: some View {
        HStack(spacing: 8) {
            chip("Favorites", selected: !showsTrash) { showsTrash = false }
            chip("Trash", selected: showsTrash) { showsTrash = true }
            Spacer()
            let count = showsTrash ? library.trashedItems.count : library.favorites.count
            NavigationLink(value: showsTrash ? YouRoute.trash : YouRoute.favorites) {
                Text("See all (\(count))").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.lime)
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { action() }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(selected ? Palette.lime : Palette.muted)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(selected ? Palette.panelRaised : Palette.panel, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var favoritesGrid: some View {
        let favorites = Array(library.favorites.prefix(30))
        if favorites.isEmpty {
            EmptyState(icon: "heart", title: "No favorites yet", message: "Tap the heart while sorting to keep a favorite close.")
                .padding(.top, 20)
        } else {
            MediaGrid(items: favorites, selection: $noSelection, grouped: false) { item in
                viewer = ViewerRequest(items: favorites, startID: item.id, title: "Favorites")
            }
            .padding(.horizontal, -6)
        }
    }

    @ViewBuilder
    private var trashGrid: some View {
        let trashed = Array(library.trashedItems.prefix(20))
        Text("Items in Trash can be restored. They're only hidden in MyRoll until you delete them from See all.")
            .font(.system(size: 12))
            .foregroundStyle(Palette.muted)
        if trashed.isEmpty {
            EmptyState(icon: "trash", title: "Trash is empty", message: "Items you swipe left will appear here.")
                .padding(.top, 20)
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(trashed) { item in
                    TrashCard(item: item) { trashPreview = item }
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: trashed.map(\.id))
        }
    }
}

/// Library split bar (photos lime / videos blue). Android `StorageBreakdownCard`, by count.
private struct LibraryBreakdownCard: View {
    let items: [MediaItem]

    var body: some View {
        let videos = items.filter(\.isVideo).count
        let photos = items.count - videos
        let total = max(items.count, 1)
        let photoShare = items.isEmpty ? 0.5 : max(0.04, min(0.96, Double(photos) / Double(total)))
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Library").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(items.count) items").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.lime)
            }
            GeometryReader { geo in
                HStack(spacing: 2) {
                    Capsule().fill(Palette.lime).frame(width: geo.size.width * photoShare)
                    Capsule().fill(Palette.videoBlue)
                }
            }
            .frame(height: 8)
            HStack(spacing: 16) {
                legend(color: Palette.lime, text: "Photos (\(photos))")
                legend(color: Palette.videoBlue, text: "Videos (\(videos))")
            }
        }
        .padding(16)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 19))
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.system(size: 12)).foregroundStyle(Palette.muted)
        }
    }
}

/// Trash card with a Restore button. Android `TrashCollectionGrid` card.
private struct TrashCard: View {
    let item: MediaItem
    let onOpen: () -> Void

    @Environment(PhotoLibrary.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onOpen) {
                Color.clear.frame(height: 140)
                    .overlay { AssetImage(asset: item.asset, pointSize: CGSize(width: 180, height: 140)) }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topLeading) {
                        if item.isVideo {
                            Text("Video")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.6), in: Capsule())
                                .padding(6)
                        }
                    }
            }
            .buttonStyle(.plain)
            Text(library.fileNames[item.id] ?? item.originalFileName())
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Button {
                withAnimation { library.restore([item]) }
                Haptics.tick()
            } label: {
                Text("Restore")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(Palette.lime, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Tapping a trash card: preview with Restore / Close (centered, not behind the tab bar).
private struct TrashPreviewSheet: View {
    let item: MediaItem

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(library.fileNames[item.id] ?? item.originalFileName())
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
            Color.black
                .frame(height: 260)
                .overlay { AssetImage(asset: item.asset, contentMode: .fit, pointSize: CGSize(width: 360, height: 260)) }
                .clipShape(RoundedRectangle(cornerRadius: 14))
            Text("This item is in MyRoll Trash. It is still on your iPhone until you delete it.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.muted)
            HStack {
                Button("Close") { dismiss() }.foregroundStyle(Palette.muted)
                Spacer()
                Button("Restore to gallery") {
                    library.restore([item])
                    dismiss()
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.lime)
            }
        }
        .padding(20)
        .presentationDetents([.medium])
        .presentationBackground(Palette.panel)
    }
}

/// "Choose profile photo". Android `AvatarPickerDialog`.
private struct AvatarPickerSheet: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let photos = Array(library.items.filter { !$0.isVideo }.prefix(60))
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose profile photo").font(.system(size: 20, weight: .semibold))
            Text("Select any photo from your gallery").font(.system(size: 13)).foregroundStyle(Palette.muted)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(photos) { item in
                        Button {
                            metadata.setAvatar(item.id)
                            dismiss()
                        } label: {
                            MediaThumbnail(item: item, cornerRadius: 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack {
                if metadata.avatarID != nil {
                    Button("Remove photo") {
                        metadata.setAvatar(nil)
                        dismiss()
                    }
                    .foregroundStyle(Color(hex: 0xFF8B9B))
                }
                Spacer()
                Button("Cancel") { dismiss() }.foregroundStyle(Palette.muted)
            }
        }
        .padding(20)
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.panel)
    }
}

// MARK: - Settings pages

struct SettingsView: View {
    @Environment(PhotoLibrary.self) private var library
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = true

    private var accessLabel: String {
        switch library.access {
        case .full: return "All photos"
        case .limited: return "Selected photos"
        case .denied: return "Off"
        case .notDetermined: return "Not asked"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Make MyRoll work the way you need.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .padding(.bottom, 6)
                SettingsRow(icon: "photo.on.rectangle", title: "Photo access", detail: accessLabel) {
                    if library.access == .limited {
                        library.presentLimitedPicker()
                    } else if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                SettingsRow(icon: "sparkles", title: "Show the quick guide again", detail: nil) {
                    hasSeenOnboarding = false
                }
                NavigationLink(value: YouRoute.privacy) { SettingsRowLabel(icon: "lock.shield", title: "Privacy & Safety", detail: nil) }
                NavigationLink(value: YouRoute.help) { SettingsRowLabel(icon: "questionmark.circle", title: "Help", detail: nil) }
                NavigationLink(value: YouRoute.guidelines) { SettingsRowLabel(icon: "hand.draw", title: "Guidelines", detail: nil) }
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
    let detail: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) { SettingsRowLabel(icon: icon, title: title, detail: detail) }
            .buttonStyle(.plain)
    }
}

private struct SettingsRowLabel: View {
    let icon: String
    let title: String
    let detail: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Palette.lime).frame(width: 24)
            Text(title).foregroundStyle(Palette.softWhite)
            Spacer()
            if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(Palette.muted) }
            Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Palette.muted)
        }
        .font(.system(size: 15))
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
        SocialLink(title: "LinkedIn", detail: "Myroll", url: "https://www.linkedin.com/company/myroll/"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Contact us")
                SettingsRow(icon: "envelope", title: "Email", detail: "divyajawalkarpc@gmail.com") {
                    if let url = URL(string: "mailto:divyajawalkarpc@gmail.com") { openURL(url) }
                }
                SectionLabel(text: "Follow MyRoll").padding(.top, 10)
                ForEach(links) { link in
                    SettingsRow(icon: "link", title: link.title, detail: link.detail) {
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
                        Text(row.title).font(.system(size: 15, weight: .semibold))
                        Text(row.detail).font(.system(size: 13)).foregroundStyle(Palette.muted)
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
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Effective date: 31 October 2026").font(.system(size: 12)).foregroundStyle(Palette.muted)
                Text("Your photos and videos").font(.system(size: 17, weight: .semibold))
                Text("MyRoll uses the access you grant to view and organize photos and videos in your iPhone's Photos library. Media actions, tags, album preferences and profile settings are stored or processed on your device. MyRoll does not upload your media or send app-usage analytics to its developer or any service. If you choose Share, iOS sends the item to the app you select.")
                    .foregroundStyle(Palette.muted)
                Text("Information collection").font(.system(size: 17, weight: .semibold))
                Text("MyRoll does not create accounts, collect your email address or age, or send usage analytics. Album names, file names, tags, album covers and profile settings stay on this device.")
                    .foregroundStyle(Palette.muted)
                Text("MyRoll is developed by Divya Jawalkar. For privacy questions, contact divyajawalkarpc@gmail.com.")
                    .foregroundStyle(Palette.muted)
                Link("Read the full privacy policy", destination: URL(string: "https://myroll.in/privacy")!)
                    .foregroundStyle(Palette.lime)
            }
            .font(.system(size: 14))
            .padding(20)
        }
        .background(Palette.ink)
        .navigationTitle("Privacy & Safety")
        .navigationBarTitleDisplayMode(.inline)
    }
}
