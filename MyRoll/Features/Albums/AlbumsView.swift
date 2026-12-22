import SwiftUI

/// Albums tab. Android equivalent: `AlbumsTabContent`.
/// Grid (1–3 columns, pinch or zoom buttons) or list; long-press and drag an album onto another to reorder.
struct AlbumsView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @AppStorage("albumColumns") private var columns = 2
    @AppStorage("albumsAsGrid") private var asGrid = true
    @State private var showCreate = false
    @State private var dropTargetID: String?

    @State private var path = NavigationPath()

    private var albums: [MediaAlbum] { metadata.ordered(library.userAlbums) }

    var body: some View {
        NavigationStack(path: $path) {
            TabScrollView(tab: .albums) {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if !library.canUseAlbums {
                        EmptyState.albumsNeedFullAccess.padding(.vertical, 30)
                    } else if albums.isEmpty {
                        EmptyState(
                            icon: "rectangle.stack.badge.plus",
                            title: "No albums yet",
                            message: "Create one, then move media into it.",
                            actionTitle: "Create an album"
                        ) { showCreate = true }
                        .padding(.vertical, 30)
                    } else if asGrid {
                        albumGrid(albums, reorderable: true)
                    } else {
                        albumList(albums, reorderable: true)
                    }

                    if !library.sharedAlbums.isEmpty {
                        SectionLabel(text: "Shared albums · \(library.sharedAlbums.count)").padding(.top, 12)
                        Text("From iCloud Shared Albums. You can view and share these; iOS doesn't let apps change them.")
                            .scaledFont(11)
                            .foregroundStyle(Palette.muted)
                        asGrid ? AnyView(albumGrid(library.sharedAlbums, reorderable: false))
                               : AnyView(albumList(library.sharedAlbums, reorderable: false))
                    }

                    if !library.smartAlbums.isEmpty {
                        SectionLabel(text: "On this iPhone").padding(.top, 12)
                        asGrid ? AnyView(albumGrid(library.smartAlbums, reorderable: false))
                               : AnyView(albumList(library.smartAlbums, reorderable: false))
                    }
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
            .simultaneousGesture(
                MagnifyGesture().onEnded { value in
                    guard asGrid else { return }
                    if value.magnification >= 1.16, columns > 1 {
                        withAnimation(.spring(response: 0.3)) { columns -= 1 }
                        Haptics.tick()
                    } else if value.magnification <= 0.86, columns < 3 {
                        withAnimation(.spring(response: 0.3)) { columns += 1 }
                        Haptics.tick()
                    }
                }
            )
            .background(Palette.ink)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                AlbumDetailView(albumID: id)
            }
            .createAlbumAlert(isPresented: $showCreate) { _ in }
        }
        .tabRoot(.albums, path: $path)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Albums").scaledFont(23, weight: .semibold)
                if library.canUseAlbums {
                    Text("\(albums.count) album\(albums.count == 1 ? "" : "s")").scaledFont(12).foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            if asGrid {
                iconButton("minus.magnifyingglass", label: "Smaller albums", enabled: columns < 3) {
                    withAnimation(.spring(response: 0.3)) { columns = min(3, columns + 1) }
                }
                iconButton("plus.magnifyingglass", label: "Bigger albums", enabled: columns > 1) {
                    withAnimation(.spring(response: 0.3)) { columns = max(1, columns - 1) }
                }
            }
            iconButton(asGrid ? "list.bullet" : "square.grid.2x2", label: asGrid ? "Show as list" : "Show as grid", enabled: true) {
                withAnimation { asGrid.toggle() }
            }
            if library.canUseAlbums {
                Button { showCreate = true } label: {
                    Image(systemName: "plus")
                        .scaledFont(15, weight: .bold)
                        .foregroundStyle(Palette.ink)
                        .frame(width: 36, height: 36)
                        .background(Palette.lime, in: Circle())
                }
                .accessibilityLabel("Create album")
            }
        }
    }

    private func iconButton(_ icon: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .scaledFont(15, weight: .medium)
                .foregroundStyle(enabled ? Palette.softWhite : Palette.muted.opacity(0.4))
                .frame(width: 36, height: 36)
                .background(Palette.panel, in: Circle())
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var coverHeight: CGFloat { columns == 1 ? 186 : columns == 2 ? 138 : 102 }

    private func albumGrid(_ list: [MediaAlbum], reorderable: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 16) {
            ForEach(list) { album in
                NavigationLink(value: album.id) {
                    VStack(alignment: .leading, spacing: 5) {
                        AlbumCover(album: album, cornerRadius: columns == 3 ? 14 : 19, height: coverHeight)
                        Text(album.title)
                            .scaledFont(columns == 3 ? 12 : 14, weight: .semibold)
                            .lineLimit(1)
                        Text("\(album.count) items")
                            .scaledFont(columns == 3 ? 10 : 12)
                            .foregroundStyle(Palette.muted)
                    }
                    .foregroundStyle(Palette.softWhite)
                }
                .buttonStyle(.plain)
                .modifier(ReorderModifier(album: album, enabled: reorderable, dropTargetID: $dropTargetID))
            }
        }
    }

    private func albumList(_ list: [MediaAlbum], reorderable: Bool) -> some View {
        LazyVStack(spacing: 10) {
            ForEach(list) { album in
                NavigationLink(value: album.id) {
                    HStack(spacing: 12) {
                        AlbumCover(album: album, cornerRadius: 15).frame(width: 62, height: 62)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(album.title).scaledFont(15, weight: .semibold).lineLimit(1)
                            Text("\(album.count) items\(album.isShared ? " · Shared" : "")")
                                .scaledFont(12)
                                .foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").scaledFont(12).foregroundStyle(Palette.muted)
                    }
                    .foregroundStyle(Palette.softWhite)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(ReorderModifier(album: album, enabled: reorderable, dropTargetID: $dropTargetID))
            }
        }
    }
}

/// Long-press an album to lift it, drop it on another album to swap places.
private struct ReorderModifier: ViewModifier {
    let album: MediaAlbum
    let enabled: Bool
    @Binding var dropTargetID: String?

    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata

    func body(content: Content) -> some View {
        if enabled {
            content
                .scaleEffect(dropTargetID == album.id ? 1.035 : 1)
                .overlay {
                    if dropTargetID == album.id {
                        RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.lime, lineWidth: 2)
                    }
                }
                .draggable(album.id) {
                    AlbumCover(album: album, cornerRadius: 14).frame(width: 90, height: 90)
                        .environment(library)
                        .environment(metadata)
                }
                .dropDestination(for: String.self) { ids, _ in
                    guard let dragged = ids.first else { return false }
                    withAnimation(.spring(response: 0.3)) {
                        metadata.moveAlbum(dragged, to: album.id, in: library.userAlbums)
                    }
                    Haptics.tick()
                    return true
                } isTargeted: { targeted in
                    withAnimation(.easeOut(duration: 0.15)) {
                        if targeted { dropTargetID = album.id } else if dropTargetID == album.id { dropTargetID = nil }
                    }
                }
        } else {
            content
        }
    }
}

/// Contents of one album, with cover picker and "Sort this album". Refetches when the library changes.
struct AlbumDetailView: View {
    let albumID: String

    @Environment(PhotoLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @State private var items: [MediaItem] = []
    @State private var showCoverPicker = false

    var body: some View {
        let album = library.album(withID: albumID)
        MediaLibraryScreen(
            title: album?.title ?? "Album",
            subtitle: album.map { "\($0.count) items" + ($0.isShared ? " · Shared album (view only)" : $0.isEditable ? "" : " · Managed by iOS") },
            items: items,
            sourceAlbum: album
        )
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if album?.isEditable == true {
                    Button { showCoverPicker = true } label: { Image(systemName: "photo") }
                        .accessibilityLabel("Choose album cover")
                }
                Button {
                    router.continueSorting(albumID: albumID)
                } label: {
                    Label("Sort this album", systemImage: "play.fill")
                        .labelStyle(.titleAndIcon)
                        .scaledFont(13, weight: .semibold)
                }
                .disabled(items.isEmpty)
            }
        }
        .task(id: library.revision) {
            guard let album else { items = []; return }
            let loaded = await library.loadItems(in: album)
            if !Task.isCancelled { items = loaded }
        }
        .sheet(isPresented: $showCoverPicker) {
            if let album { CoverPickerSheet(album: album, items: items) }
        }
    }
}

/// "Album cover" sheet. Android equivalent: the cover picker bottom sheet.
struct CoverPickerSheet: View {
    let album: MediaAlbum
    let items: [MediaItem]

    @Environment(MetadataStore.self) private var metadata
    @Environment(\.dismiss) private var dismiss

    private var photos: [MediaItem] { items.filter { !$0.isVideo } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Album cover").scaledFont(22, weight: .semibold)
                        Text("Choose a photo from \(album.title)").scaledFont(13).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Button("Use default") {
                        metadata.setCover(nil, for: album.id)
                        dismiss()
                    }
                    .scaledFont(13, weight: .semibold)
                    .foregroundStyle(Palette.lime)
                }
                if photos.isEmpty {
                    Text("This album has no photos to use as a cover yet.")
                        .scaledFont(13)
                        .foregroundStyle(Palette.muted)
                        .padding(.vertical, 30)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(photos) { item in
                            Button {
                                metadata.setCover(item.id, for: album.id)
                                dismiss()
                            } label: {
                                MediaThumbnail(item: item, cornerRadius: 10)
                                    .overlay(alignment: .topTrailing) {
                                        if metadata.coverID(for: album.id) == item.id {
                                            Image(systemName: "checkmark.circle.fill")
                                                .scaledFont(20)
                                                .foregroundStyle(Palette.lime)
                                                .padding(5)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Palette.panel)
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
    }
}
