import SwiftUI

/// You tab: profile, favorites, MyRoll Trash, settings, help and privacy. Android equivalent: `YouTabContent`.
struct YouView: View {
    @Environment(PhotoLibrary.self) private var library
    @AppStorage("profileName") private var profileName = ""
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var editingName = false
    @State private var nameDraft = ""

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "person.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(Palette.lime)
                            .frame(width: 56, height: 56)
                            .background(Palette.panelRaised, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profileName.isEmpty ? "You" : profileName).font(.system(size: 20, weight: .semibold))
                            Text("\(library.items.count) photos and videos").font(.system(size: 13)).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Button("Edit") {
                            nameDraft = profileName
                            editingName = true
                        }
                        .foregroundStyle(Palette.lime)
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(Palette.panel)

                Section {
                    NavigationLink {
                        MediaGridScreen(title: "Favorites", items: library.favorites)
                    } label: {
                        row("heart.fill", "Favorites", detail: "\(library.favorites.count)")
                    }
                    NavigationLink {
                        TrashView()
                    } label: {
                        row("trash", "MyRoll Trash", detail: "\(library.trashed.count)")
                    }
                } header: {
                    SectionLabel(text: "Collections")
                }
                .listRowBackground(Palette.panel)

                Section {
                    row("photo.on.rectangle", "Photo access", detail: accessLabel)
                    if library.access == .limited {
                        Button {
                            library.presentLimitedPicker()
                        } label: {
                            row("plus.circle", "Choose more photos", detail: nil)
                        }
                    }
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        row("gearshape", "Open iPhone Settings", detail: nil)
                    }
                    Button {
                        hasSeenOnboarding = false
                    } label: {
                        row("questionmark.circle", "Show how Sort works", detail: nil)
                    }
                } header: {
                    SectionLabel(text: "Settings")
                }
                .listRowBackground(Palette.panel)

                Section {
                    NavigationLink { HelpView() } label: { row("hand.draw", "Gestures and help", detail: nil) }
                    NavigationLink { PrivacyView() } label: { row("lock.shield", "Privacy", detail: nil) }
                    row("info.circle", "Version", detail: appVersion)
                } header: {
                    SectionLabel(text: "About")
                }
                .listRowBackground(Palette.panel)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.ink)
            .navigationTitle("You")
            .alert("Your name", isPresented: $editingName) {
                TextField("Name", text: $nameDraft)
                Button("Cancel", role: .cancel) {}
                Button("Save") { profileName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines) }
            } message: {
                Text("Used for your greeting on Home. Stored only on this iPhone.")
            }
        }
    }

    private var accessLabel: String {
        switch library.access {
        case .full: return "All photos"
        case .limited: return "Selected photos"
        case .denied: return "Off"
        case .notDetermined: return "Not asked"
        }
    }

    private func row(_ icon: String, _ title: String, detail: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Palette.lime).frame(width: 24)
            Text(title).foregroundStyle(Palette.softWhite)
            Spacer()
            if let detail { Text(detail).foregroundStyle(Palette.muted) }
        }
    }
}

/// MyRoll Trash. Items are only hidden in MyRoll until the user empties the Trash.
/// Android equivalent: `TrashCollectionGrid`.
struct TrashView: View {
    @Environment(PhotoLibrary.self) private var library
    @State private var selected: Set<String> = []
    @State private var confirmEmpty = false
    @State private var errorMessage: String?

    var body: some View {
        let items = library.trashedItems
        ScrollView {
            Text("Items here are hidden in MyRoll only. Tap to select, then restore them or delete them from your iPhone. Deleted items stay in Photos › Recently Deleted for 30 days.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.muted)
                .padding(16)
            if items.isEmpty {
                EmptyState(icon: "trash", title: "Trash is empty", message: "Swipe left on any photo in Sort to send it here.")
                    .padding(.top, 40)
            } else {
                MediaGrid(items: items, selected: selected) { item in
                    if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) }
                }
            }
        }
        .background(Palette.ink)
        .navigationTitle("MyRoll Trash")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !items.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(selected.count == items.count ? "Select none" : "Select all") {
                        selected = selected.count == items.count ? [] : Set(items.map(\.id))
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Restore\(selected.isEmpty ? " all" : "")") {
                        library.restore(targets(items))
                        selected = []
                    }
                    Spacer()
                    Button("Delete\(selected.isEmpty ? " all" : "")", role: .destructive) { confirmEmpty = true }
                        .foregroundStyle(Palette.danger)
                }
            }
        }
        .confirmationDialog(
            "Delete \(targets(items).count) item(s) from your iPhone?",
            isPresented: $confirmEmpty,
            titleVisibility: .visible
        ) {
            Button("Delete from iPhone", role: .destructive) { delete(targets(items)) }
        } message: {
            Text("iOS will ask you to confirm. Items stay in Photos › Recently Deleted for 30 days.")
        }
        .errorAlert($errorMessage)
    }

    private func targets(_ items: [MediaItem]) -> [MediaItem] {
        selected.isEmpty ? items : items.filter { selected.contains($0.id) }
    }

    private func delete(_ items: [MediaItem]) {
        Task {
            do {
                try await library.deletePermanently(items)
                selected = []
            } catch {
                // The user tapping "Don't Allow" in the iOS prompt also lands here; keep items in Trash.
                errorMessage = "Nothing was deleted. \(error.localizedDescription)"
            }
        }
    }
}

struct HelpView: View {
    private struct Tip: Identifiable {
        let title: String
        let detail: String
        var id: String { title }
    }

    private let tips = [
        Tip(title: "Swipe up / down", detail: "Next or previous photo while sorting full screen."),
        Tip(title: "Swipe left", detail: "Send the photo to MyRoll Trash. Restore it from You › MyRoll Trash."),
        Tip(title: "Heart", detail: "Mark as favorite. It also shows in the Photos app's Favorites."),
        Tip(title: "Move", detail: "Tap to choose an album. Press and hold for your recent albums."),
        Tip(title: "Tap the photo", detail: "Hide or show the controls."),
        Tip(title: "Undo", detail: "Most actions show an Undo button for a few seconds."),
    ]

    var body: some View {
        List(tips) { tip in
            VStack(alignment: .leading, spacing: 4) {
                Text(tip.title).font(.system(size: 15, weight: .semibold))
                Text(tip.detail).font(.system(size: 13)).foregroundStyle(Palette.muted)
            }
            .padding(.vertical, 4)
            .listRowBackground(Palette.panel)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.ink)
        .navigationTitle("Gestures and help")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Your media stays on your iPhone.").font(.system(size: 20, weight: .semibold))
                Text("MyRoll has no account, no analytics, no ads, and no cloud sync. It reads your photo library only to show and organize it on this device. Favorites and albums are saved in your iPhone's Photos library. Your name and MyRoll Trash are stored only inside the app.")
                    .foregroundStyle(Palette.muted)
                Link("Read the full privacy policy", destination: URL(string: "https://myroll.in/privacy")!)
                    .foregroundStyle(Palette.lime)
            }
            .font(.system(size: 14))
            .padding(20)
        }
        .background(Palette.ink)
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
