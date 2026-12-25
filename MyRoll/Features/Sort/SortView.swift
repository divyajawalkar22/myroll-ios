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
    /// Kept between launches, so a shuffled list stays in the same order.
    @AppStorage("shuffleSeed") private var shuffleSeed = 0
    @State private var cache = SortListCache()
    /// Contents of the album being sorted, read in the background.
    @State private var albumContents: AlbumContents?
    @State private var currentID: String?
    @State private var immersive = false
    /// Show the first item once the list is ready.
    @State private var startsAtTop = false
    /// Brought back by undo, but not in the list yet: albums are read again in the background.
    @State private var returningID: String?

    private var filter: MediaFilter { MediaFilter(rawValue: filterRaw) ?? .all }
    private var order: MediaSortOrder { MediaSortOrder(rawValue: orderRaw) ?? .newest }
    private var scopeAlbum: MediaAlbum? { album(in: router.sortScope) }

    private func album(in scope: SortScope) -> MediaAlbum? {
        guard case .album(let id) = scope else { return nil }
        return library.album(withID: id)
    }

    private func list(scope: SortScope, filter: MediaFilter, order: MediaSortOrder, seed: Int) -> [MediaItem] {
        if order.usesSizes && !library.sizes.isReady { return [] }
        let sizes = order.usesSizes ? library.sizes.version : 0
        return cache.items(for: "\(library.revision)|\(scope)|\(filter)|\(order)|\(seed)|\(sizes)|\(albumContents?.version.uuidString ?? "")") {
            let base: [MediaItem]
            switch scope {
            case .all: base = library.items
            // An album deleted elsewhere falls back to the whole library.
            case .album(let id) where library.album(withID: id) == nil: base = library.items
            case .album(let id):
                let contents = albumContents?.albumID == id ? albumContents?.items ?? [] : []
                base = contents.filter { !library.isTrashed($0.id) }.map { library.current($0) }
            case .favorites: base = library.favorites
            case .oldScreenshots: base = library.oldScreenshots()
            case .day(let day): base = library.items.filter { $0.date.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false }
            }
            return order.apply(filter.apply(base), shuffleSeed: seed) { library.sizes.bytes(of: $0) }
        }
    }

    var body: some View {
        let items = list(scope: router.sortScope, filter: filter, order: order, seed: shuffleSeed)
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
                        grouped: order.isByDate,
                        onOpen: { item in
                            currentID = item.id
                            withAnimation(.easeInOut(duration: 0.2)) { gridMode = false }
                        },
                        empty: emptyState
                    )
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: MyRollTabBar.height) }
                }
                .background(Palette.ink)
            } else {
                MediaStage(
                    items: items,
                    currentID: $currentID,
                    sourceAlbum: scopeAlbum,
                    onItemReturned: bringBack,
                    session: router.sortSession,
                    isOnScreen: router.selectedTab == .sort,
                    isImmersive: $immersive,
                    onRefresh: pullToRefresh,
                    empty: emptyState
                ) {
                    header(items: items)
                }
            }
        }
        .onAppear {
            ensureCurrent(items)
            handleRequest()
        }
        .onChange(of: items.count) {
            ensureCurrent(items)
            sharePosition(in: items)
        }
        .task(id: "\(router.sortScope)|\(library.revision)") {
            guard let album = scopeAlbum else { albumContents = nil; return }
            let loaded = await library.loadItems(in: album)
            if !Task.isCancelled { albumContents = AlbumContents(albumID: album.id, items: loaded) }
        }
        .task(id: "\(order.usesSizes)|\(library.revision)") {
            if order.usesSizes { await library.sizes.load(library.allItems) }
        }
        .onChange(of: currentID) {
            if let currentID { lastSortedID = currentID }
            sharePosition(in: items)
        }
        .onChange(of: immersive) { router.hidesTabBar = immersive }
        .onChange(of: gridMode) { router.barScrolledAway = false }
        .onChange(of: router.sortRequest) { handleRequest() }
    }

    private func sharePosition(in items: [MediaItem]) {
        guard let index = items.firstIndex(where: { $0.id == currentID }) else {
            router.sortPosition = nil
            return
        }
        router.sortPosition = SortPosition(item: items[index], index: index, count: items.count)
    }

    private var emptyState: EmptyState {
        if library.items.isEmpty { return .noMedia(in: library) }
        if order.usesSizes && !library.sizes.isReady {
            let sizes = library.sizes
            return EmptyState(icon: "arrow.up.arrow.down", title: "Reading file sizes…",
                              message: sizes.totalCount == 0 ? "This is only slow the first time."
                                : "\(sizes.readCount.formatted()) of \(sizes.totalCount.formatted()). This is only slow the first time.")
        }
        let showAll = { startOver(scope: .all, filter: .all, order: order) }
        switch router.sortScope {
        case .favorites:
            return EmptyState(icon: "heart", title: "No favorites yet", message: "Tap the heart while sorting to keep a favorite close.",
                              actionTitle: "Show everything", action: showAll)
        case .oldScreenshots:
            return EmptyState(icon: "camera.viewfinder", title: "No old screenshots", message: "Screenshots older than 30 days show up here.",
                              actionTitle: "Show everything", action: showAll)
        case .day:
            return EmptyState(icon: "photo", title: "Nothing here yet", message: "New photos and videos from this day show up here.",
                              actionTitle: "Show everything", action: showAll)
        case .album(let id) where library.album(withID: id) != nil && albumContents?.albumID != id:
            return EmptyState(icon: "rectangle.stack", title: "Opening album…", message: "Your photos and videos will appear here.")
        case .all, .album:
            return EmptyState(icon: "photo", title: "No media to show", message: "Nothing here matches this filter or album.",
                              actionTitle: "Show everything", action: showAll)
        }
    }

    /// Shows an item that undo brought back, in the current list if it belongs there.
    private func bringBack(_ item: MediaItem) {
        if list(scope: router.sortScope, filter: filter, order: order, seed: shuffleSeed).contains(where: { $0.id == item.id }) {
            currentID = item.id
            return
        }
        returningID = item.id
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard returningID == item.id else { return }
            // It belongs to another album or filter, so widen to the whole library.
            returningID = nil
            router.sortScope = .all
            filterRaw = MediaFilter.all.rawValue
            currentID = item.id
        }
    }

    private func ensureCurrent(_ items: [MediaItem]) {
        if let id = returningID, items.contains(where: { $0.id == id }) {
            returningID = nil
            currentID = id
            return
        }
        if startsAtTop {
            startsAtTop = items.isEmpty
            currentID = items.first?.id
            return
        }
        if let currentID, items.contains(where: { $0.id == currentID }) { return }
        currentID = items.first { $0.id == lastSortedID }?.id ?? items.first?.id
    }

    private func handleRequest() {
        guard let request = router.sortRequest else { return }
        router.sortRequest = nil
        switch request {
        case .shortcut, .day: gridMode = false
        case .resume, .shuffle: break
        }
        switch request {
        case .resume:
            gridMode = false
            currentID = nil
            ensureCurrent(list(scope: router.sortScope, filter: filter, order: order, seed: shuffleSeed))
        case .shuffle:
            gridMode = false
            startOver(scope: router.sortScope, filter: filter, order: .shuffle)
            router.sortSession.show("Shuffled")
        case .shortcut(.shuffle):
            startOver(scope: .all, filter: .all, order: .shuffle)
        case .shortcut(.videos):
            startOver(scope: .all, filter: .videos, order: order)
        case .shortcut(.favorites):
            startOver(scope: .favorites, filter: .all, order: order)
        case .shortcut(.screenshots):
            startOver(scope: .oldScreenshots, filter: .all, order: order)
        case .day(let day):
            startOver(scope: .day(day), filter: .all, order: order)
        }
    }

    /// Reads the library again and starts from the top, in the same order. A shuffled list gets a new mix.
    private func pullToRefresh() {
        library.refresh()
        withAnimation { startOver(scope: router.sortScope, filter: filter, order: order) }
        router.sortSession.show(order == .shuffle ? "Shuffled" : "Refreshed")
    }

    /// Shows a list from its first item. Shuffle always gets a new mix.
    private func startOver(scope: SortScope, filter: MediaFilter, order: MediaSortOrder) {
        let seed = order == .shuffle ? Shuffle.newSeed() : shuffleSeed
        let first = list(scope: scope, filter: filter, order: order, seed: seed).first?.id
        router.sortScope = scope
        filterRaw = filter.rawValue
        orderRaw = order.rawValue
        shuffleSeed = seed
        currentID = first
        startsAtTop = first == nil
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
                .accessibilityIdentifier("sort-filter")

                Spacer()

                Menu {
                    ForEach(MediaSortOrder.allCases) { option in
                        Button {
                            startOver(scope: router.sortScope, filter: filter, order: option)
                        } label: {
                            if option == order { Label(option.rawValue, systemImage: "arrow.up.arrow.down") } else { Text(option.rawValue) }
                        }
                    }
                } label: {
                    HeaderPill(title: order.shortLabel, trailingIcon: "chevron.down")
                }
                .accessibilityIdentifier("sort-order")

                if library.access == .limited {
                    Button { library.presentLimitedPicker() } label: {
                        Image(systemName: "plus.rectangle.on.rectangle")
                            .scaledFont(16, weight: .semibold)
                            .frame(width: 36, height: 36).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Choose more photos and videos")
                }

                if !gridMode {
                    Button { withAnimation { immersive = true } } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .scaledFont(16, weight: .semibold)
                            .frame(width: 36, height: 36).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Full screen")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 10)
            .padding(.top, 2)

            if !library.userAlbums.isEmpty || router.sortScope != .all {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        scopeChip(title: "All", selected: router.sortScope == .all) { router.sortScope = .all }
                        if router.sortScope == .favorites {
                            scopeChip(title: "Favorites", selected: true) { router.sortScope = .all }
                        } else if router.sortScope == .oldScreenshots {
                            scopeChip(title: "Old screenshots", selected: true) { router.sortScope = .all }
                        } else if case .day(let day) = router.sortScope {
                            scopeChip(title: DayGroup.label(for: day), selected: true) { router.sortScope = .all }
                        }
                        ForEach(metadata.ordered(library.userAlbums)) { album in
                            let selected = router.sortScope == .album(album.id)
                            scopeChip(title: album.title, selected: selected) {
                                router.sortScope = selected ? .all : .album(album.id)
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
                Text(title).scaledFont(11, weight: selected ? .bold : .medium).lineLimit(1)
                if selected && title != "All" {
                    Image(systemName: "xmark").scaledFont(9, weight: .bold)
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

/// Remembers the last list, because building it on every redraw is slow for large libraries.
private final class SortListCache {
    private var key: String?
    private var items: [MediaItem] = []

    func items(for newKey: String, build: () -> [MediaItem]) -> [MediaItem] {
        if newKey != key {
            items = build()
            key = newKey
        }
        return items
    }
}

private struct AlbumContents {
    let albumID: String
    let items: [MediaItem]
    /// Tells the list cache that the contents were read again.
    let version = UUID()
}
