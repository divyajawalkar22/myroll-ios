import Photos
import SwiftUI

/// Name and photo together. Nothing is saved until Done. Android equivalent: `EditProfileScreen`.
struct EditProfileSheet: View {
    @Environment(MetadataStore.self) private var metadata
    @Environment(\.dismiss) private var dismiss
    @AppStorage("profileName") private var savedName = ""
    @State private var draft = ProfileAvatar.Draft(name: "", photoID: nil)
    @State private var isChoosingPhoto = false
    @FocusState private var nameFocused: Bool

    private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A blank name is only allowed when there was no name before (a photo-only change).
    private var canSave: Bool {
        (name != savedName || draft.photoID != metadata.avatarID) && !(name.isEmpty && !savedName.isEmpty)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Button { isChoosingPhoto = true } label: {
                    VStack(spacing: 10) {
                        ProfileAvatar(size: 96, draft: draft)
                        Text("Change photo").scaledFont(14, weight: .semibold).foregroundStyle(Palette.softWhite)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Change photo")
                .accessibilityAddTraits(.isButton)
                .padding(.top, 20)
                .padding(.bottom, 24)

                VStack(alignment: .leading, spacing: 8) {
                    TextField("", text: $draft.name, prompt: Text("Name").foregroundStyle(Palette.muted))
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .focused($nameFocused)
                        .onChange(of: draft.name) { if draft.name.count > 40 { draft.name = String(draft.name.prefix(40)) } }
                        .scaledFont(16)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(nameFocused ? Palette.softWhite.opacity(0.6) : Palette.panelRaised, lineWidth: 1.5)
                        }
                        .accessibilityLabel("Name")
                    Text(name.isEmpty && !savedName.isEmpty ? "Add a name to save." : "Shown on the You tab. Stays on this iPhone.")
                        .scaledFont(12)
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 4)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .background(Palette.ink)
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.tint(Palette.softWhite) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        savedName = name
                        if draft.photoID != metadata.avatarID { metadata.setAvatar(draft.photoID) }
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(!canSave)
                }
            }
        }
        .foregroundStyle(Palette.softWhite)
        .onAppear { draft = ProfileAvatar.Draft(name: savedName, photoID: metadata.avatarID) }
        .sheet(isPresented: $isChoosingPhoto) { AvatarPickerSheet(current: draft.photoID) { draft.photoID = $0 } }
    }
}

/// "Choose profile photo". Android `AvatarPhotoSheet`.
struct AvatarPickerSheet: View {
    let current: String?
    /// Nil removes the photo.
    let onSelect: (String?) -> Void

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Choose profile photo").scaledFont(20, weight: .semibold).accessibilityAddTraits(.isHeader)
                Spacer()
                if current != nil {
                    Button("Remove photo") { choose(nil) }.scaledFont(14).foregroundStyle(Palette.error)
                }
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(library.items.filter { !$0.isVideo }) { item in
                        Button { choose(item.id) } label: { MediaThumbnail(item: item, cornerRadius: 10) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding([.horizontal, .top], 20)
        .foregroundStyle(Palette.softWhite)
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
    }

    private func choose(_ id: String?) {
        onSelect(id)
        dismiss()
    }
}

/// The profile photo, large, with a way to change it. Tap anywhere to close.
struct AvatarViewer: View {
    let onChange: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("profileName") private var profileName = ""

    var body: some View {
        VStack(spacing: 20) {
            ProfileAvatar(size: 280)
            if !profileName.isEmpty { Text(profileName).scaledFont(18, weight: .heavy) }
            Button("Change photo") {
                dismiss()
                onChange()
            }
            .buttonStyle(ProfileButtonStyle())
            .frame(width: 160)
        }
        .foregroundStyle(Palette.softWhite)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.ink)
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .accessibilityAction(.escape) { dismiss() }
    }
}

/// The gray buttons under the profile.
struct ProfileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(13, weight: .semibold)
            .foregroundStyle(Palette.softWhite)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(Palette.panelRaised.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle().inset(by: -5))
    }
}

/// Trash, full screen: swipe up and down through it, then restore or delete. Closes when Trash is empty.
/// Android equivalent: `TrashViewer`.
struct TrashViewer: View {
    let startID: String

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var currentID: String?
    @State private var errorMessage: String?

    var body: some View {
        let items = library.trashedItems
        ZStack {
            Palette.ink.ignoresSafeArea()
            pages(items).ignoresSafeArea()
            VStack {
                HStack(spacing: 4) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left").scaledFont(18, weight: .semibold).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Back to Trash")
                    Text("Trash").scaledFont(17, weight: .bold)
                    Spacer()
                    if let age = trashAge(items) {
                        Text(age)
                            .scaledFont(13)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Palette.panel.opacity(0.8), in: Capsule())
                            .padding(.trailing, 12)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
                .background(Palette.ink.opacity(0.55), ignoresSafeAreaEdges: .top)
                Spacer()
                HStack(spacing: 10) {
                    Button { delete(items) } label: { label("Delete", color: Palette.danger, background: Palette.panelRaised) }
                    Button { restore(items) } label: { label("Restore", color: Palette.onLime, background: Palette.lime) }
                }
                .buttonStyle(.plain)
                .padding(16)
                .background(Palette.ink.opacity(0.55), ignoresSafeAreaEdges: .bottom)
            }
        }
        .foregroundStyle(Palette.softWhite)
        .onAppear { currentID = startID }
        .onChange(of: items.isEmpty) { if items.isEmpty { dismiss() } }
        .errorAlert($errorMessage)
    }

    private func pages(_ items: [MediaItem]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    ZStack {
                        AssetImage(asset: item.asset, contentMode: .fit, pointSize: nil)
                        if item.isVideo {
                            Image(systemName: "play.fill").font(.system(size: 26)).shadow(color: .black.opacity(0.6), radius: 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .containerRelativeFrame(.vertical)
                    .accessibilityElement()
                    .accessibilityLabel(item.isVideo ? "Video in Trash" : "Photo in Trash")
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition(id: $currentID)
        .scrollIndicators(.hidden)
    }

    /// Nothing leaves by itself on iPhone, so this counts up where Android counts down.
    private func trashAge(_ items: [MediaItem]) -> String? {
        guard let item = current(in: items)?.item, let date = library.trash.date(of: item.id) else { return nil }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date())).day ?? 0
        return days <= 0 ? "In Trash since today" : days == 1 ? "In Trash for 1 day" : "In Trash for \(days) days"
    }

    private func label(_ title: String, color: Color, background: Color) -> some View {
        Text(title)
            .scaledFont(16, weight: .heavy)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(background, in: Capsule())
    }

    /// The item on screen, and the one that takes its place when it leaves.
    private func current(in items: [MediaItem]) -> (item: MediaItem, next: String?)? {
        guard let index = items.firstIndex(where: { $0.id == currentID }) ?? items.indices.first else { return nil }
        let next = items.indices.contains(index + 1) ? index + 1 : index - 1
        return (items[index], items.indices.contains(next) ? items[next].id : nil)
    }

    private func restore(_ items: [MediaItem]) {
        guard let (item, next) = current(in: items) else { return }
        Haptics.tick()
        library.restore([item])
        currentID = next
    }

    /// iOS asks the user to confirm first.
    private func delete(_ items: [MediaItem]) {
        guard let (item, next) = current(in: items) else { return }
        Haptics.press()
        Task {
            do {
                try await library.deletePermanently([item])
                currentID = next
            } catch {
                // Saying no to iOS's question is not an error.
                if (error as? PHPhotosError)?.code != .userCancelled { errorMessage = "Nothing was deleted. \(error.localizedDescription)" }
            }
        }
    }
}
