import SwiftUI

/// Search tab: find albums and months, or browse the timeline. Android equivalent: `SearchTabContent`.
struct SearchView: View {
    @Environment(PhotoLibrary.self) private var library
    @State private var query = ""
    @State private var groups: [MonthGroup<MediaItem>] = []

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var matchingAlbums: [MediaAlbum] {
        guard !trimmedQuery.isEmpty else { return [] }
        return (library.userAlbums + library.smartAlbums).filter { $0.title.localizedCaseInsensitiveContains(trimmedQuery) }
    }

    private var matchingGroups: [MonthGroup<MediaItem>] {
        guard !trimmedQuery.isEmpty else { return groups }
        return groups.filter { $0.label.localizedCaseInsensitiveContains(trimmedQuery) }
    }

    var body: some View {
        NavigationStack {
            List {
                if !matchingAlbums.isEmpty {
                    Section {
                        ForEach(matchingAlbums) { album in
                            NavigationLink {
                                AlbumDetailView(albumID: album.id)
                            } label: {
                                HStack(spacing: 12) {
                                    AlbumCover(album: album).frame(width: 44)
                                    VStack(alignment: .leading) {
                                        Text(album.title)
                                        Text("\(album.count) items").font(.caption).foregroundStyle(Palette.muted)
                                    }
                                }
                            }
                        }
                    } header: {
                        SectionLabel(text: "Albums")
                    }
                    .listRowBackground(Palette.panel)
                }

                Section {
                    if matchingGroups.isEmpty {
                        Text(trimmedQuery.isEmpty ? "No photos or videos yet." : "No results for \"\(trimmedQuery)\".")
                            .foregroundStyle(Palette.muted)
                    }
                    ForEach(matchingGroups) { group in
                        NavigationLink {
                            MediaGridScreen(title: group.label, subtitle: "\(group.items.count) items", items: group.items)
                        } label: {
                            TimelineRow(group: group)
                        }
                    }
                } header: {
                    SectionLabel(text: "Timeline")
                }
                .listRowBackground(Palette.panel)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.ink)
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Albums, months or years")
            .task(id: library.revision) {
                groups = Timeline.monthGroups(library.items) { $0.date }
            }
        }
    }
}

private struct TimelineRow: View {
    let group: MonthGroup<MediaItem>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(group.label).font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(group.items.count)").font(.system(size: 13)).foregroundStyle(Palette.muted)
            }
            HStack(spacing: 4) {
                ForEach(group.items.prefix(4)) { item in
                    MediaThumbnail(item: item)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                ForEach(0..<max(0, 4 - group.items.count), id: \.self) { _ in
                    Color.clear.aspectRatio(1, contentMode: .fit)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
