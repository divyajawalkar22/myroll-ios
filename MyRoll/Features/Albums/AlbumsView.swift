import Photos
import SwiftUI

/// Albums tab: the user's albums as stacks of photos, or every photo by month.
/// Android equivalent: `AlbumsTabContent`.
struct AlbumsView: View {
    private enum Mode { case albums, photos }

    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(AppRouter.self) private var router
    @Environment(ProStore.self) private var pro
    @Environment(LockedStore.self) private var locked
    @AppStorage("albumColumns") private var columns = 2
    @AppStorage("albumsAsGrid") private var asGrid = true
    @AppStorage("photoColumns") private var photoColumns = 4
    @State private var mode = Mode.albums
    @State private var showCreate = false
    @State private var dropTargetID: String?
    @State private var coverAlbum: MediaAlbum?
    @State private var calendar = MediaCalendar<MediaItem>()
    @State private var viewer: ViewerRequest?
    @State private var path = NavigationPath()
    @State private var isLockedOpen = false
    @State private var isUnlocking = false
    @State private var lockedProblem: String?

    private var albums: [MediaAlbum] { metadata.ordered(library.userAlbums) }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header
                TabScrollView(tab: .albums) {
                    if mode == .albums { albumsPage } else { photosPage }
                }
                // Each view keeps its own place, starting at the top.
                .id(mode)
                .scrollIndicators(.hidden)
                .simultaneousGesture(pinch)
            }
            .background(Palette.ink)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { AlbumDetailView(albumID: $0) }
            .createAlbumAlert(isPresented: $showCreate) { _ in }
            .sheet(item: $coverAlbum) { CoverPickerSheet(album: $0) }
            .mediaViewer($viewer)
        }
        .tabRoot(.albums, path: $path)
        .fullScreenCover(isPresented: $isLockedOpen) {
            LockedAlbumView()
                .environment(locked)
                .environment(metadata)
                .preferredColorScheme(.dark)
                .tint(Palette.lime)
        }
        .alert("Locked", isPresented: Binding(get: { lockedProblem != nil }, set: { if !$0 { lockedProblem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(lockedProblem ?? "")
        }
        .task(id: mode == .photos ? library.revision : -1) {
            guard mode == .photos else { return }
            let sorted = await MediaCalendar<MediaItem>.make(library.items)
            if !Task.isCancelled { calendar = sorted }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Albums")
                    .scaledFont(26, weight: .black)
                    .kerning(-0.8)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if library.canUseAlbums {
                    Button { pro.run(.albums) { showCreate = true } } label: { roundIcon("plus") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Create album")
                }
                Menu { if mode == .albums { albumOptions } else { photoOptions } } label: { roundIcon("ellipsis") }
                    .accessibilityLabel("More album options")
            }
            HStack(spacing: 8) {
                pill("Albums", .albums)
                pill("Photos", .photos)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private func roundIcon(_ name: String) -> some View {
        Image(systemName: name)
            .scaledFont(16, weight: .semibold)
            .foregroundStyle(Palette.softWhite)
            .frame(width: 38, height: 38)
            .background(Palette.panel, in: Circle())
            .contentShape(Circle().inset(by: -4))
    }

    private func pill(_ title: String, _ value: Mode) -> some View {
        let isSelected = mode == value
        return Button { mode = value } label: {
            Text(title)
                .scaledFont(13, weight: .bold)
                .foregroundStyle(isSelected ? Palette.ink : Palette.muted)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(isSelected ? Palette.softWhite : Palette.panel, in: Capsule())
                .contentShape(Capsule().inset(by: -5))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("albums-\(title.lowercased())")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var albumOptions: some View {
        Button(asGrid ? "List view" : "Grid view", systemImage: asGrid ? "list.bullet" : "square.grid.2x2") {
            withAnimation { asGrid.toggle() }
        }
        if asGrid {
            Button("Bigger albums", systemImage: "plus.magnifyingglass") { setColumns(columns - 1) }.disabled(columns <= 1)
            Button("Smaller albums", systemImage: "minus.magnifyingglass") { setColumns(columns + 1) }.disabled(columns >= 3)
        }
        Text("Hold an album to reorder or change its cover")
    }

    @ViewBuilder
    private var photoOptions: some View {
        Button("Bigger photos", systemImage: "plus.magnifyingglass") { setPhotoColumns(photoColumns - 1) }.disabled(photoColumns <= 3)
        Button("Smaller photos", systemImage: "minus.magnifyingglass") { setPhotoColumns(photoColumns + 1) }.disabled(photoColumns >= 5)
    }

    private func setColumns(_ count: Int) {
        guard (1...3).contains(count) else { return }
        withAnimation(.spring(response: 0.3)) { columns = count }
        Haptics.tick()
    }

    private func setPhotoColumns(_ count: Int) {
        guard (3...5).contains(count) else { return }
        withAnimation(.spring(response: 0.3)) { photoColumns = count }
        Haptics.tick()
    }

    /// Spread two fingers for bigger tiles, pinch for more of them.
    private var pinch: some Gesture {
        MagnifyGesture().onEnded { value in
            let step = value.magnification >= 1.16 ? -1 : value.magnification <= 0.86 ? 1 : 0
            guard step != 0 else { return }
            if mode == .photos { setPhotoColumns(photoColumns + step) } else if asGrid { setColumns(columns + step) }
        }
    }

    // MARK: Albums

    private var albumsPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !library.canUseAlbums {
                EmptyState.albumsNeedFullAccess.padding(.vertical, 30)
                // Locked photos stay reachable, whatever MyRoll may see in Photos.
                if locked.hasContents { tiles { lockedTile } }
            } else if albums.isEmpty && !locked.hasContents {
                EmptyState(icon: "heart.fill", title: "No albums yet", message: "Create one, then move media into it.",
                           actionTitle: "Create an album") { pro.run(.albums) { showCreate = true } }
                    .padding(.vertical, 30)
            } else {
                if let first = albums.first { userTile(first, style: .hero).padding(.horizontal, 4).padding(.vertical, 6) }
                tiles {
                    ForEach(albums.dropFirst()) { userTile($0, style: tileStyle) }
                    lockedTile
                    Button { pro.run(.albums) { showCreate = true } } label: { NewAlbumTile(style: tileStyle) }.buttonStyle(.plain)
                }
            }
            iOSAlbums("Shared albums", library.sharedAlbums,
                      note: "From iCloud Shared Albums. You can view and share these; iOS doesn't let apps change them.")
            iOSAlbums("On this iPhone", library.smartAlbums, note: nil)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 24)
    }

    private var lockedTile: some View {
        Button(action: openLocked) { LockedAlbumTile(style: asGrid ? (columns >= 3 ? .compact : .regular) : .row) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("locked-album")
    }

    /// An empty Locked needs Pro. One with photos always opens, so nobody has to pay to get them back.
    private func openLocked() {
        guard locked.hasContents else { return pro.run(.locked) { unlockAndOpen() } }
        unlockAndOpen()
    }

    private func unlockAndOpen() {
        guard !isUnlocking else { return }
        isUnlocking = true
        Task {
            let answer = await LockedAuth.ask()
            isUnlocking = false
            switch answer {
            case .open: isLockedOpen = true
            case .cancelled: break
            case .failed(let message): lockedProblem = message
            }
        }
    }

    private var tileStyle: AlbumTile.Style { asGrid ? (columns >= 3 ? .compact : .regular) : .row }

    private func tiles<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: columns >= 3 ? 14 : 18, alignment: .top), count: asGrid ? columns : 1),
                  alignment: .leading, spacing: asGrid ? 16 : 6, content: content)
    }

    private func userTile(_ album: MediaAlbum, style: AlbumTile.Style) -> some View {
        NavigationLink(value: album.id) { AlbumTile(album: album, style: style) }
            .buttonStyle(FanButtonStyle())
            .contextMenu {
                Button("Open", systemImage: "rectangle.stack") { path.append(album.id) }
                Button("Change cover", systemImage: "photo") { coverAlbum = album }
                Button("Sort this album", systemImage: "arrow.up.arrow.down") { router.continueSorting(albumID: album.id) }
                Text("Hold and drag to reorder")
            }
            .modifier(ReorderModifier(album: album, enabled: true, dropTargetID: $dropTargetID))
    }

    /// Albums that only exist on iPhones.
    @ViewBuilder
    private func iOSAlbums(_ title: String, _ list: [MediaAlbum], note: String?) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: title)
                if let note { Text(note).scaledFont(11).foregroundStyle(Palette.muted) }
            }
            .padding(.top, 12)
            tiles {
                ForEach(list) { album in
                    NavigationLink(value: album.id) { AlbumTile(album: album, style: tileStyle) }.buttonStyle(FanButtonStyle())
                }
            }
        }
    }

    // MARK: Photos

    /// Every photo and video that isn't in Trash, newest first, by month.
    @ViewBuilder
    private var photosPage: some View {
        if library.items.isEmpty {
            EmptyState.noMedia(in: library).padding(.vertical, 60)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: min(max(photoColumns, 3), 5)), spacing: 2) {
                ForEach(calendar.months) { month in
                    Section {
                        ForEach(month.items) { item in
                            Button { viewer = ViewerRequest(items: library.items, startID: item.id, title: "Photos") } label: { photo(item) }
                                .buttonStyle(.plain)
                        }
                    } header: {
                        Text(DateText.month(month.year, month.month))
                            .scaledFont(15, weight: .heavy)
                            .accessibilityAddTraits(.isHeader)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.top, 16)
                            .padding(.bottom, 8)
                    }
                }
            }
            .padding(.bottom, 24)
        }
    }

    private func photo(_ item: MediaItem) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { AssetImage(asset: item.asset) }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if item.isVideo {
                    Image(systemName: "play.fill")
                        .font(.system(size: 8))
                        .frame(width: 18, height: 18)
                        .background(Color.black.opacity(0.4), in: Circle())
                        .padding(4)
                }
            }
            .foregroundStyle(Palette.softWhite)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel(item.isVideo ? "Video" : "Photo")
    }
}

// MARK: - Tiles

private struct AlbumFanKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

private extension EnvironmentValues {
    /// 1 while an album is pressed: its photos spread out like prints in a hand.
    var albumFan: CGFloat {
        get { self[AlbumFanKey.self] }
        set { self[AlbumFanKey.self] = newValue }
    }
}

private struct FanButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.albumFan, configuration.isPressed && !reduceMotion ? 1 : 0)
            .animation(.spring(response: 0.35, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

/// One album as a stack of photos with its name and count.
private struct AlbumTile: View {
    enum Style { case hero, regular, compact, row }

    let album: MediaAlbum
    let style: Style

    private var countText: String { album.count == 1 ? "1 item" : "\(album.count.formatted()) items" }

    var body: some View {
        Group {
            switch style {
            case .hero:
                AlbumStack(album: album, style: style)
                    .frame(height: 190)
                    .overlay(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(album.title).scaledFont(20, weight: .black)
                            Text(countText).scaledFont(12).foregroundStyle(Palette.muted)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, 40)
                        .padding(.bottom, 14)
                        .background(LinearGradient(colors: [.clear, Palette.ink.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22))
                    }
            case .regular, .compact:
                VStack(alignment: .leading, spacing: 0) {
                    AlbumStack(album: album, style: style)
                        .aspectRatio(1, contentMode: .fit)
                        .padding(.bottom, style == .compact ? 8 : 10)
                    Text(album.title).scaledFont(style == .compact ? 13 : 14, weight: .heavy)
                    Text(countText).scaledFont(style == .compact ? 11 : 12).foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                .padding(.horizontal, 4)
            case .row:
                HStack(spacing: 14) {
                    AlbumStack(album: album, style: style).frame(width: 58, height: 58).padding(4)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(album.title).scaledFont(14, weight: .heavy)
                        Text(album.isShared ? "\(countText) · Shared" : countText).scaledFont(12).foregroundStyle(Palette.muted)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 9)
            }
        }
        .foregroundStyle(Palette.softWhite)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The cover in front and two recent photos tilted behind it.
private struct AlbumStack: View {
    let album: MediaAlbum
    let style: AlbumTile.Style

    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(\.albumFan) private var fan

    private var corner: CGFloat { style == .hero ? 22 : style == .regular ? 16 : 12 }
    private var spread: CGFloat { style == .hero ? 10 : style == .regular ? 5 : 3 }
    private var fanSpread: CGFloat { style == .hero ? 12 : style == .regular ? 7 : style == .compact ? 4 : 3 }

    var body: some View {
        let coverID = metadata.coverID(for: album.id) ?? album.cover?.localIdentifier
        let behind = Array(album.recent.filter { $0.localIdentifier != coverID && !library.isTrashed($0.localIdentifier) }.prefix(2))
        ZStack {
            if behind.count > 1 {
                back(behind[1]).opacity(0.7)
                    .rotationEffect(.degrees((style == .hero ? -4 : -7) - 5 * fan))
                    .offset(x: -(spread + fanSpread * fan), y: 3)
            }
            if let first = behind.first {
                back(first).opacity(0.8)
                    .rotationEffect(.degrees((style == .hero ? 4 : 6) + 5 * fan))
                    .offset(x: spread + fanSpread * fan, y: 3)
            }
            Color.clear
                .overlay { AlbumCoverImage(album: album) }
                .clipShape(RoundedRectangle(cornerRadius: corner))
                .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
        }
        .accessibilityHidden(true)
    }

    private func back(_ asset: PHAsset) -> some View {
        Palette.panel
            .overlay { AssetImage(asset: asset, pointSize: CGSize(width: 180, height: 180)) }
            .clipShape(RoundedRectangle(cornerRadius: corner))
    }
}

/// The dashed "New album" tile at the end.
private struct NewAlbumTile: View {
    let style: AlbumTile.Style

    var body: some View {
        Group {
            if style == .row {
                HStack(spacing: 14) {
                    outline(corner: 12).frame(width: 58, height: 58).padding(4)
                    Text("New album").scaledFont(14, weight: .heavy)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 9)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    outline(corner: style == .compact ? 12 : 16)
                        .aspectRatio(1, contentMode: .fit)
                        .padding(.bottom, style == .compact ? 8 : 10)
                    Text("New album").scaledFont(style == .compact ? 13 : 14, weight: .heavy)
                }
                .padding(.horizontal, 4)
            }
        }
        .foregroundStyle(Palette.muted)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func outline(corner: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: corner)
            .strokeBorder(Palette.dashedLine, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .overlay { Image(systemName: "plus").font(.system(size: 21, weight: .medium)) }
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
    @State private var coverAlbum: MediaAlbum?

    var body: some View {
        let album = library.album(withID: albumID)
        MediaLibraryScreen(
            title: album?.title ?? "Album",
            subtitle: subtitle(of: album),
            items: items,
            sourceAlbum: album,
            largeTitle: true
        )
        .toolbar {
            if let album, album.isEditable {
                ToolbarItem(placement: .primaryAction) {
                    Button("Choose album cover", systemImage: "photo") { coverAlbum = album }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { router.continueSorting(albumID: albumID) } label: {
                    Image(systemName: "arrow.up.arrow.down").fontWeight(.bold).foregroundStyle(Palette.onLime)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .tint(Palette.lime)
                .disabled(items.isEmpty)
                .accessibilityLabel("Sort this album")
            }
        }
        .task(id: library.revision) {
            guard let album else { items = []; return }
            let loaded = await library.loadItems(in: album)
            if !Task.isCancelled { items = loaded }
        }
        .sheet(item: $coverAlbum) { CoverPickerSheet(album: $0) }
    }

    /// "12 photos · 3 videos"
    private func subtitle(of album: MediaAlbum?) -> String {
        let videos = items.filter(\.isVideo).count
        let count = HomeMemory.countLabel(photos: items.count - videos, videos: videos)
        let text = count.isEmpty ? (album?.count ?? 0 > 0 ? " " : "Empty") : count
        return album?.isShared == true ? "\(text) · Shared album (view only)" : text
    }
}

/// "Album cover" sheet. Android equivalent: the cover picker bottom sheet.
struct CoverPickerSheet: View {
    let album: MediaAlbum

    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(\.dismiss) private var dismiss
    /// Nil while the album is being read.
    @State private var photos: [MediaItem]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Album cover").scaledFont(18, weight: .semibold)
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
                if photos == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30)
                } else if photos?.isEmpty == true {
                    Text("This album has no photos to use as a cover yet.")
                        .scaledFont(13)
                        .foregroundStyle(Palette.muted)
                        .padding(.vertical, 30)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(photos ?? []) { item in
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
        .task { photos = await library.loadItems(in: album).filter { !$0.isVideo } }
        .background(Palette.panel)
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
    }
}
