import SwiftUI

/// Albums tab: your albums plus useful iPhone smart albums. Android equivalent: `AlbumsTabContent`.
struct AlbumsView: View {
    @Environment(PhotoLibrary.self) private var library
    @State private var showCreate = false
    @State private var path: [String] = []

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(text: "My albums · \(library.userAlbums.count)")
                    if library.userAlbums.isEmpty {
                        EmptyState(
                            icon: "rectangle.stack.badge.plus",
                            title: "No albums yet",
                            message: "Create one to start organizing.",
                            actionTitle: "Create an album"
                        ) { showCreate = true }
                        .padding(.vertical, 30)
                    } else {
                        albumGrid(library.userAlbums)
                    }

                    if !library.smartAlbums.isEmpty {
                        SectionLabel(text: "On this iPhone").padding(.top, 10)
                        albumGrid(library.smartAlbums)
                    }
                }
                .padding(16)
            }
            .background(Palette.ink)
            .navigationTitle("Albums")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showCreate = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Create album")
                }
            }
            .createAlbumAlert(isPresented: $showCreate) { _ in }
            .navigationDestination(for: String.self) { id in
                AlbumDetailView(albumID: id)
            }
        }
    }

    private func albumGrid(_ albums: [MediaAlbum]) -> some View {
        LazyVGrid(columns: columns, spacing: 18) {
            ForEach(albums) { album in
                NavigationLink(value: album.id) {
                    VStack(alignment: .leading, spacing: 6) {
                        AlbumCover(album: album)
                        Text(album.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.softWhite)
                            .lineLimit(1)
                        Text("\(album.count) items")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Contents of one album. Refetches whenever the library changes.
struct AlbumDetailView: View {
    let albumID: String

    @Environment(PhotoLibrary.self) private var library
    @State private var items: [MediaItem] = []

    var body: some View {
        let album = library.album(withID: albumID)
        MediaGridScreen(
            title: album?.title ?? "Album",
            subtitle: album.map { "\($0.count) items" + ($0.isEditable ? "" : " · Managed by iOS") },
            items: items,
            sourceAlbum: album
        )
        .task(id: library.revision) {
            if let album { items = library.items(in: album) } else { items = [] }
        }
    }
}
