import SwiftUI

/// The caption under a photo or video: the day it was taken leads, because file names mean little to people.
/// Tapping it opens the details. Android equivalent: `MediaDetails`.
struct MediaCaption: View {
    let item: MediaItem
    let onOpen: () -> Void
    let onEdit: () -> Void
    @Environment(PhotoLibrary.self) private var library

    var body: some View {
        let taken = TakenDate(item.date)
        let line = [taken?.ago, library.albumName(of: item).map { "In \($0)" }, taken?.time].compactMap { $0 }.joined(separator: "  ·  ")
        VStack(alignment: .leading, spacing: 3) {
            Text(taken?.day ?? library.displayName(of: item))
                .scaledFont(16, weight: .heavy)
                .lineLimit(1)
                .padding(.trailing, 48)
            HStack(spacing: 4) {
                Text(line).scaledFont(11).lineLimit(1)
                Image(systemName: "chevron.right").scaledFont(9, weight: .semibold)
            }
            .foregroundStyle(Palette.mutedWarm)
        }
        .shadow(color: .black.opacity(0.6), radius: 3)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        // Not a Button: a swipe that starts here must turn the page without opening the details.
        .onTapGesture(perform: onOpen)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the details")
        .accessibilityIdentifier("sort-caption")
        .overlay(alignment: .topTrailing) {
            Text("Edit")
                .scaledFont(13, weight: .semibold)
                .foregroundStyle(Palette.lime)
                .shadow(color: .black.opacity(0.6), radius: 3)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .onTapGesture(perform: onEdit)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("sort-edit")
        }
    }
}

struct MediaDetailsSheet: View {
    let item: MediaItem
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @State private var size: String?
    @State private var isRenaming = false
    @State private var newTitle = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Details")
                    .scaledFont(18, weight: .heavy)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 10)
                row("Name", metadata.titles[item.id] ?? library.displayName(of: item))
                    .overlay(alignment: .trailing) {
                        Button(action: rename) {
                            Image(systemName: "pencil").scaledFont(17).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Change name")
                    }
                if let taken = TakenDate(item.date) { row("Taken", taken.full) }
                row("Album", library.albumName(of: item) ?? "Not in an album")
                row("Size", size ?? " ")
                let tags = metadata.tags(for: item.id)
                if !tags.isEmpty { row("Tags", tags.joined(separator: ", ")) }
            }
            .padding(20)
            .padding(.top, 10)
        }
        .foregroundStyle(Palette.softWhite)
        .task {
            await library.loadNames(for: [item])
            let bytes = await library.sizes.load(item)
            size = bytes.map(Formatting.storageSize) ?? "Not known. It may only be in iCloud."
        }
        .alert("Name", isPresented: $isRenaming) {
            TextField("Name", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Save") { metadata.setTitle(newTitle, for: item.id) }
        } message: {
            Text("Shown in MyRoll and found by Search. iOS doesn't let apps rename the file, so it keeps its name in Photos. Leave it empty to use the file name.")
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
    }

    /// Part of the editor, like on Android. The Pro screen shows once this sheet has closed.
    private func rename() {
        guard pro.isPro else {
            dismiss()
            pro.run(.editor) {}
            return
        }
        newTitle = metadata.titles[item.id] ?? ""
        isRenaming = true
    }

    private func row(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            Palette.panelRaised.frame(height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label).foregroundStyle(Palette.muted).frame(minWidth: 60, alignment: .leading)
                Text(value).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scaledFont(14)
            .padding(.vertical, 14)
        }
        .accessibilityElement(children: .combine)
    }
}
