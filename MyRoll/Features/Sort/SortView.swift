import SwiftUI

/// Sort tab. Opens on the full-screen sorter; the Grid pill switches to a date-grouped grid.
/// Android equivalent: `SortScreen` + `SortHeader`.
struct SortView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(AppRouter.self) private var router
    @AppStorage("sortFilter") private var filterRaw = MediaFilter.all.rawValue
    @AppStorage("sortOrder") private var orderRaw = MediaSortOrder.newest.rawValue
    @AppStorage("lastSortedID") private var lastSortedID = ""
    @AppStorage("sortGridMode") private var gridMode = false
    @State private var scopeItems: [MediaItem] = []
    @State private var currentID: String?
    @State private var immersive = false

    private var filter: MediaFilter { MediaFilter(rawValue: filterRaw) ?? .all }
    private var order: MediaSortOrder { MediaSortOrder(rawValue: orderRaw) ?? .newest }
    private var scopeAlbum: MediaAlbum? { router.sortScopeAlbumID.flatMap { library.album(withID: $0) } }

    private var visible: [MediaItem] {
        let base = scopeAlbum == nil
            ? library.items
            : scopeItems.filter { !library.isTrashed($0.id) }.map { library.current($0) }
        return order.apply(filter.apply(base))
    }

    var body: some View {
        let items = visible
        ZStack {
            if gridMode {
                VStack(spacing: 0) {
                    header(items: items)
                        .padding(.bottom, 4)
                        .background(Palette.ink)
                    MediaLibraryScreen(
                        title: "Sort",
                        items: items,
                        sourceAlbum: scopeAlbum,
                        onOpen: { item in
                            currentID = item.id
                            withAnimation(.easeInOut(duration: 0.2)) { gridMode = false }
                        }
                    )
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: MyRollTabBar.height) }
                }
                .background(Palette.ink)
            } else {
                MediaStage(
                    items: items,
                    currentID: $currentID,
                    sourceAlbum: scopeAlbum,
                    isImmersive: $immersive
                ) {
                    header(items: items)
                }
            }
        }
        .task(id: "\(library.revision)|\(router.sortScopeAlbumID ?? "")") {
            if let album = scopeAlbum { scopeItems = library.items(in: album) } else { scopeItems = [] }
        }
        .onAppear { ensureCurrent(items) }
        .onChange(of: items.count) { ensureCurrent(items) }
        .onChange(of: currentID) {
            if let currentID { lastSortedID = currentID }
        }
        .onChange(of: immersive) { router.hidesTabBar = immersive }
        .onChange(of: router.resumeSortRequested) { handleResume() }
        .onAppear { handleResume() }
    }

    private func ensureCurrent(_ items: [MediaItem]) {
        if let currentID, items.contains(where: { $0.id == currentID }) { return }
        currentID = items.first { $0.id == lastSortedID }?.id ?? items.first?.id
    }

    private func handleResume() {
        guard router.resumeSortRequested else { return }
        router.resumeSortRequested = false
        gridMode = false
        currentID = nil
        ensureCurrent(visible)
    }

    // MARK: Header

    private func header(items: [MediaItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { gridMode.toggle() }
                } label: {
                    HeaderPill(title: gridMode ? "Sort" : "Grid",
                               icon: gridMode ? "arrow.up.arrow.down" : "square.grid.3x3",
                               highlighted: gridMode)
                }
                .buttonStyle(.plain)

                Menu {
                    ForEach(MediaFilter.allCases) { option in
                        Button {
                            filterRaw = option.rawValue
                        } label: {
                            if option == filter { Label(option.rawValue, systemImage: "checkmark") } else { Text(option.rawValue) }
                        }
                    }
                } label: {
                    HeaderPill(title: filter.rawValue, trailingIcon: "chevron.down")
                }

                Spacer()

                Menu {
                    ForEach(MediaSortOrder.allCases) { option in
                        Button {
                            orderRaw = option.rawValue
                        } label: {
                            if option == order { Label(option.rawValue, systemImage: "arrow.up.arrow.down") } else { Text(option.rawValue) }
                        }
                    }
                } label: {
                    HeaderPill(title: order.shortLabel, trailingIcon: "chevron.down")
                }

                if !gridMode {
                    Button { withAnimation { immersive = true } } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityLabel("Full screen")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 10)
            .padding(.top, 2)

            if !library.userAlbums.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        scopeChip(title: "All", selected: router.sortScopeAlbumID == nil) { router.sortScopeAlbumID = nil }
                        ForEach(metadata.ordered(library.userAlbums)) { album in
                            let selected = router.sortScopeAlbumID == album.id
                            scopeChip(title: album.title, selected: selected) {
                                router.sortScopeAlbumID = selected ? nil : album.id
                                currentID = nil
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
        .foregroundStyle(Palette.softWhite)
    }

    private func scopeChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 11, weight: selected ? .bold : .medium)).lineLimit(1)
                if selected && title != "All" {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
            }
            .foregroundStyle(selected ? Palette.ink : Palette.softWhite)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(selected ? Palette.lime : Palette.panelRaised, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}
