import SwiftUI

/// "Tag this memory" sheet. Android equivalent: `TagEditorSheet`.
struct TagEditorSheet: View {
    let item: MediaItem
    let onSaved: (String) -> Void

    @Environment(MetadataStore.self) private var metadata
    @Environment(\.dismiss) private var dismiss
    @State private var tags: [String] = []
    @State private var text = ""
    @State private var loaded = false

    private var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var suggestions: [MetadataStore.TagInfo] {
        metadata.tagSuggestions.filter { info in
            !tags.contains { $0.caseInsensitiveCompare(info.name) == .orderedSame }
                && (query.isEmpty || info.name.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tag this memory").font(.system(size: 22, weight: .semibold))
            Text("Your tags stay private in this app and help Search find this item.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.muted)

            HStack(spacing: 10) {
                TextField("Search or create a tag", text: $text)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .onSubmit(add)
                    .onChange(of: text) { if text.count > 32 { text = String(text.prefix(32)) } }
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 14))
                Button("Add", action: add)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.lime)
                    .disabled(query.isEmpty)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(text: "On this item")
                    if tags.isEmpty {
                        Text("No tags yet. Add one above, like Travel or Birthday.")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.muted)
                    } else {
                        FlowLayout(spacing: 8) {
                            ForEach(tags, id: \.self) { tag in
                                Button {
                                    withAnimation { tags.removeAll { $0 == tag } }
                                } label: {
                                    HStack(spacing: 5) {
                                        Text(tag)
                                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Palette.ink)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 9)
                                    .background(Palette.lime, in: RoundedRectangle(cornerRadius: 18))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove tag \(tag)")
                            }
                        }
                    }

                    let pinned = suggestions.filter(\.pinned)
                    let recent = suggestions.filter { !$0.pinned }
                    if !pinned.isEmpty {
                        SectionLabel(text: "Pinned")
                        suggestionChips(pinned)
                    }
                    if !recent.isEmpty {
                        SectionLabel(text: "Recently used")
                        suggestionChips(recent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Button("Cancel") { dismiss() }.foregroundStyle(Palette.muted)
                Spacer()
                Button("Save tags") {
                    let wasTagged = !metadata.tags(for: item.id).isEmpty
                    metadata.setTags(tags, for: item.id)
                    onSaved(tags.isEmpty ? (wasTagged ? "Tags removed" : "No tags added") : "Tags saved")
                    dismiss()
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.lime)
            }
        }
        .padding(20)
        .foregroundStyle(Palette.softWhite)
        .background(Palette.panel)
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            tags = metadata.tags(for: item.id)
        }
    }

    private func suggestionChips(_ list: [MetadataStore.TagInfo]) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(list) { info in
                HStack(spacing: 0) {
                    Button {
                        withAnimation { tags = MetadataStore.normalizeTags(tags + [info.name]) }
                    } label: {
                        Text(info.name)
                            .font(.system(size: 12, weight: .medium))
                            .padding(.leading, 13)
                            .padding(.trailing, 6)
                            .padding(.vertical, 9)
                    }
                    Button {
                        metadata.togglePin(info.name)
                    } label: {
                        Image(systemName: info.pinned ? "star.fill" : "star")
                            .font(.system(size: 11))
                            .foregroundStyle(info.pinned ? Palette.lime : Palette.muted)
                            .frame(width: 34, height: 34)
                    }
                    .accessibilityLabel(info.pinned ? "Unpin \(info.name)" : "Pin \(info.name)")
                }
                .buttonStyle(.plain)
                .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }

    private func add() {
        guard !query.isEmpty else { return }
        withAnimation { tags = MetadataStore.normalizeTags(tags + [query]) }
        text = ""
    }
}

/// Wrapping row layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
