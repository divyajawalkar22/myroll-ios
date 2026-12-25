import SwiftUI

/// Tags on one item, shown like comments: the tags on it as a list, the other tags as chips, and a box to add one.
/// Every change is saved at once. Android equivalent: `TagEditorSheet`.
struct TagEditorSheet: View {
    let item: MediaItem

    @Environment(MetadataStore.self) private var metadata
    @State private var draft = ""
    @State private var shake: CGFloat = 0
    @State private var renaming: String?
    @State private var newName = ""
    @State private var deleting: String?

    private var tags: [String] { metadata.tags(for: item.id) }
    private var isFull: Bool { tags.count >= MetadataStore.maxTags }

    private func isOnItem(_ tag: String) -> Bool { tags.contains { $0.lowercased() == tag.lowercased() } }

    var body: some View {
        let counts = metadata.tagCounts
        let suggestions = metadata.tagSuggestions.filter { !isOnItem($0.name) }
        VStack(alignment: .leading, spacing: 0) {
            Text("Tags · on this \(item.isVideo ? "video" : "photo")")
                .scaledFont(13, weight: .heavy)
                .foregroundStyle(Palette.muted)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16)
                .padding(.top, 24)
                .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(tags, id: \.self) { tag in
                        row(tag, count: counts[tag.lowercased()] ?? 0)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if tags.isEmpty {
                        Text("No tags yet").scaledFont(12).foregroundStyle(Palette.muted).padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)

            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(suggestions) { chip($0) } }.padding(.horizontal, 12)
                }
                .offset(x: shake)
                .padding(.top, 10)
            }
            input.padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 8)
        }
        .foregroundStyle(Palette.softWhite)
        .presentationDetents([.height(380), .large])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
        .alert("Rename tag", isPresented: isPresented($renaming), presenting: renaming) { tag in
            TextField("Tag", text: $newName).textInputAutocapitalization(.words)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { withAnimation { metadata.renameTag(tag, to: newName) } }
        }
        .alert("Delete tag", isPresented: isPresented($deleting), presenting: deleting) { tag in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { withAnimation { metadata.deleteTag(tag) } }
        } message: { tag in
            Text("Delete tag “\(tag)” from all photos?")
        }
    }

    private func isPresented(_ tag: Binding<String?>) -> Binding<Bool> {
        Binding(get: { tag.wrappedValue != nil }, set: { if !$0 { tag.wrappedValue = nil } })
    }

    private func row(_ tag: String, count: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "tag")
                .scaledFont(15)
                .foregroundStyle(Palette.lime)
                .frame(width: 36, height: 36)
                .background(Palette.panelRaised, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(tag).scaledFont(15, weight: .heavy)
                if count > 0 { Text(count == 1 ? "1 photo" : "\(count) photos").scaledFont(12).foregroundStyle(Palette.muted) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Button { withAnimation { metadata.setTags(tags.filter { $0 != tag }, for: item.id) } } label: {
                Image(systemName: "xmark").scaledFont(13, weight: .semibold).foregroundStyle(Palette.muted).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(tag)")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .contextMenu { options(tag) }
    }

    private func chip(_ info: MetadataStore.TagInfo) -> some View {
        Button { if isFull { shakeChips() } else { add(info.name) } } label: {
            Text(info.pinned ? "★ \(info.name)" : info.name)
                .scaledFont(13, weight: .semibold)
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .overlay { Capsule().strokeBorder(Palette.panelRaised, lineWidth: 1) }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .contextMenu { options(info.name) }
        .accessibilityLabel("Add \(info.name)")
    }

    @ViewBuilder
    private func options(_ tag: String) -> some View {
        let isPinned = metadata.tagLibrary[tag.lowercased()]?.pinned == true
        Button(isPinned ? "Unpin" : "Pin to top", systemImage: isPinned ? "star.slash" : "star") { metadata.togglePin(tag) }
        Button("Rename", systemImage: "pencil") {
            newName = tag
            renaming = tag
        }
        Button("Delete tag", systemImage: "trash", role: .destructive) { deleting = tag }
    }

    private var input: some View {
        HStack(spacing: 8) {
            TextField("", text: $draft, prompt: Text(isFull ? "\(MetadataStore.maxTags) tags max" : "Add a tag…").foregroundStyle(Palette.muted))
                .textInputAutocapitalization(.words)
                .submitLabel(.send)
                .onSubmit(submit)
                .onChange(of: draft) { if draft.count > 32 { draft = String(draft.prefix(32)) } }
                .scaledFont(14)
                .padding(.horizontal, 16)
                .frame(minHeight: 42)
                .background(Palette.ink, in: Capsule())
                .overlay { Capsule().strokeBorder(Palette.panelRaised, lineWidth: 1) }
                .accessibilityLabel("New tag")
            Button(action: submit) {
                Image(systemName: "arrow.up")
                    .scaledFont(16, weight: .bold)
                    .foregroundStyle(Palette.onLime)
                    .frame(width: 42, height: 42)
                    .background(Palette.lime, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add tag")
        }
        .disabled(isFull)
        .opacity(isFull ? 0.5 : 1)
    }

    private func submit() {
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        add(metadata.tagLibrary[typed.lowercased()]?.name ?? typed)
        draft = ""
    }

    private func add(_ tag: String) {
        guard !isFull, !isOnItem(tag) else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { metadata.setTags(tags + [tag], for: item.id) }
    }

    /// "No": the item already has all the tags it can carry.
    private func shakeChips() {
        Haptics.press()
        shake = 10
        withAnimation(.spring(response: 0.15, dampingFraction: 0.2)) { shake = 0 }
    }
}
