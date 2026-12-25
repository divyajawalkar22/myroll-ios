import SwiftUI

enum HomeRoute: Hashable {
    case day(Date)
    case month(title: String, year: Int, month: Int)
    case recent, favorites, trash, oldScreenshots
    case review(ReviewCategory)
    case album(String)
}

/// Home tab: circles, stats, memories, clean up, recently added, Trash and albums.
/// Android equivalent: `HomeTabContent`.
struct HomeView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(AppRouter.self) private var router
    @Environment(ProStore.self) private var pro
    @State private var model = HomeModel()
    @State private var review = GalleryReview()
    @State private var viewer: ViewerRequest?
    /// A photo tapped in a widget. It opens over the day it belongs to.
    @State private var widgetViewer: ViewerRequest?
    @State private var seed = 0
    @State private var path = NavigationPath()

    // What each circle last showed, so its dot appears only for something new.
    @AppStorage("homeSeenMemoryDay") private var seenMemoryDay = ""
    @AppStorage("homeSeenFavorites") private var seenFavorites = ""
    @AppStorage("homeSeenToday") private var seenToday = 0.0

    var body: some View {
        NavigationStack(path: $path) {
            TabScrollView(tab: .home) {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if library.access == .limited { LimitedAccessCard().padding(.horizontal, 16) }
                    if library.items.isEmpty {
                        EmptyState.noMedia(in: library).padding(.vertical, 60)
                    } else {
                        circles
                        if let content = model.content {
                            RollStatsCard(perDay: content.perDay) { openDay($0) }
                                .padding(.horizontal, 16)
                            memoriesSection(content.memories)
                        }
                        CleanupSection(review: review, seed: seed) { route in pro.run(.cleanup) { path.append(route) } }
                        GetProCard()
                        recentSection
                    }
                    trashCard
                    if library.canUseAlbums { albumsSection }
                }
                .padding(.top, 4)
                .padding(.bottom, 20)
                .swipeRightToOpenCamera { router.isCameraOpen = true }
            }
            .scrollIndicators(.hidden)
            .refreshable {
                seed += 1
                library.refresh()
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
            .background(Palette.ink)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: HomeRoute.self) { destination($0) }
            .mediaViewer($viewer)
        }
        .tabRoot(.home, path: $path)
        .mediaViewer($widgetViewer)
        .onChange(of: router.homeRequest, initial: true) { openWidgetLink() }
        .onChange(of: router.retaps[.home]) { seed += 1 }
        .task(id: "\(library.revision)|\(seed)") {
            await model.load(library.items, seed: seed)
            markFirstVisit()
        }
        // Every tab is created at launch, so this waits until Home is really open.
        .task(id: router.selectedTab == .home ? library.revision : -1) {
            guard router.selectedTab == .home, !library.items.isEmpty else { return }
            await review.check(library)
        }
    }

    // MARK: Lists

    @ViewBuilder
    private func destination(_ route: HomeRoute) -> some View {
        switch route {
        case .album(let id): AlbumDetailView(albumID: id)
        case .trash: MediaLibraryScreen(title: "Trash", items: library.trashedItems, isTrash: true, grouped: false)
        case .review: MediaLibraryScreen(title: title(of: route), items: items(in: route), grouped: false)
        default: MediaLibraryScreen(title: title(of: route), items: items(in: route))
        }
    }

    private func title(of route: HomeRoute) -> String {
        switch route {
        case .day(let day): return day.formatted(.dateTime.day().month(.abbreviated).year())
        case .month(let title, _, _): return title
        case .recent: return "Recently added"
        case .favorites: return "Favorites"
        case .trash: return "Trash"
        case .oldScreenshots: return "Old screenshots"
        case .review(let category): return category.rawValue
        case .album(let id): return library.album(withID: id)?.title ?? "Album"
        }
    }

    private func items(in route: HomeRoute) -> [MediaItem] {
        let calendar = Calendar.current
        switch route {
        case .day(let day):
            return library.items.filter { $0.date.map { calendar.isDate($0, inSameDayAs: day) } ?? false }
        case .month(_, let year, let month):
            return library.items.filter { item in
                guard let date = item.date else { return false }
                let c = calendar.dateComponents([.year, .month], from: date)
                return c.year == year && c.month == month
            }
        case .recent: return library.items
        case .favorites: return library.favorites
        case .oldScreenshots: return library.oldScreenshots()
        case .review(let category):
            return (review.findings?.ids(in: category) ?? []).compactMap { library.itemsByID[$0] }
        case .trash, .album: return []
        }
    }

    // MARK: Header

    private var header: some View {
        Text("myroll")
            .scaledFont(22, weight: .black)
            .kerning(-0.6)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(alignment: .leading) {
                Button { router.isCameraOpen = true } label: {
                    Image(systemName: "camera")
                        .scaledFont(20, weight: .medium)
                        .foregroundStyle(Palette.softWhite)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open camera")
                .padding(.leading, 8)
            }
            .overlay(alignment: .trailing) {
                Button { pro.run(.search) { router.selectedTab = .search } } label: {
                    Image(systemName: "magnifyingglass")
                        .scaledFont(17, weight: .medium)
                        .foregroundStyle(Palette.softWhite)
                        .frame(width: 44, height: 44)
                        .background(Palette.panel, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search")
                .padding(.trailing, 12)
            }
    }

    // MARK: Circles

    private var circles: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                if library.items.count > 1 {
                    StoryCircle(label: "Surprise me", item: item(model.content?.surpriseCoverID), icon: "shuffle", style: .shuffle) {
                        router.open(.shuffle)
                    }
                }
                ContinueCircle()
                if let memory = model.content?.memories.first {
                    StoryCircle(label: "Memory", item: item(memory.coverID), hasNews: seenMemoryDay != Self.today) {
                        pro.run(.memories) {
                            seenMemoryDay = Self.today
                            open(memory)
                        }
                    }
                }
                if let favorite = library.favorites.first {
                    StoryCircle(label: "Favorites", item: favorite, hasNews: hasNewFavorites) {
                        seenFavorites = model.content?.favoritesKey ?? seenFavorites
                        path.append(HomeRoute.favorites)
                    }
                }
                StoryCircle(label: "Today", item: item(model.content?.todayCoverID), icon: "clock", hasNews: hasNewToday) {
                    if pro.isPro { seenToday = max(seenToday, model.content?.latestToday ?? 0) }
                    openDay(Date())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private static var today: String { Date().formatted(.iso8601.year().month().day()) }

    private var hasNewFavorites: Bool {
        guard let key = model.content?.favoritesKey else { return false }
        return !seenFavorites.isEmpty && key != seenFavorites
    }

    private var hasNewToday: Bool { (model.content?.latestToday ?? 0) > seenToday }

    /// On the very first visit everything counts as seen, except today's memory.
    private func markFirstVisit() {
        guard seenFavorites.isEmpty, let content = model.content, !library.items.isEmpty else { return }
        seenFavorites = content.favoritesKey
        seenToday = content.latestToday
    }

    private func item(_ id: String?) -> MediaItem? { id.flatMap { library.itemsByID[$0] } }

    // MARK: Memories

    private func openDay(_ day: Date) { pro.run(.memories) { path.append(HomeRoute.day(day)) } }

    private func openWidgetLink() {
        guard let link = router.homeRequest else { return }
        router.homeRequest = nil
        let route = HomeRoute.day(link.day)
        path = NavigationPath([route])
        let dayItems = items(in: route)
        guard let id = link.photoID, dayItems.contains(where: { $0.id == id }) else { return }
        widgetViewer = ViewerRequest(items: dayItems, startID: id, title: title(of: route))
    }

    /// Opens the memory's photo in the viewer, kept inside that memory's photos.
    private func open(_ memory: HomeMemory) {
        let route: HomeRoute
        switch memory.target {
        case .day(let day): route = .day(day)
        case let .month(title, year, month): route = .month(title: title, year: year, month: month)
        case .favorites: route = .favorites
        case .single(let id):
            if let item = item(id) { viewer = ViewerRequest(items: [item], startID: id, title: memory.title) }
            return
        }
        viewer = ViewerRequest(items: items(in: route), startID: memory.coverID, title: title(of: route))
    }

    @ViewBuilder
    private func memoriesSection(_ memories: [HomeMemory]) -> some View {
        if !memories.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HomeSectionHeader(title: "Memories", action: "Shuffle") { withAnimation { seed += 1 } }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(memories) { memory in
                            MemoryCard(memory: memory, cover: item(memory.coverID)) {
                                // Favorites are free.
                                if memory.target == .favorites { open(memory) } else { pro.run(.memories) { open(memory) } }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .frame(height: 168)
                // A new shuffle starts at the first card.
                .id(seed)
            }
        }
    }

    // MARK: Recently added

    private var recentSection: some View {
        let recent = Array(library.items.prefix(6))
        return VStack(alignment: .leading, spacing: 0) {
            HomeSectionHeader(title: "Recently added", action: "See all") { path.append(HomeRoute.recent) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                ForEach(recent) { item in
                    Button {
                        viewer = ViewerRequest(items: library.items, startID: item.id, title: "Recently added")
                    } label: {
                        PlainThumbnail(item: item)
                    }
                    .buttonStyle(.plain)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 16)
        }
    }

    // MARK: Trash

    @ViewBuilder
    private var trashCard: some View {
        let count = library.trashedItems.count
        if count > 0 {
            Button { path.append(HomeRoute.trash) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "trash")
                        .scaledFont(17)
                        .frame(width: 40, height: 40)
                        .background(Palette.panelRaised, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(count == 1 ? "1 item in Trash" : "\(count.formatted()) items in Trash").scaledFont(14, weight: .bold).lineLimit(1)
                        Text("Restore anything you still want").scaledFont(12).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                    Text("View").scaledFont(13, weight: .bold)
                }
                .foregroundStyle(Palette.softWhite)
                .padding(14)
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.softWhite.opacity(0.08)) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
        }
    }

    // MARK: Albums

    private var albumsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeSectionHeader(title: "Albums", action: "See all") { router.selectedTab = .albums }
            if library.userAlbums.isEmpty {
                Text("Your albums will appear here after you organize media.")
                    .scaledFont(13)
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(metadata.ordered(library.userAlbums).prefix(10)) { album in
                            NavigationLink(value: HomeRoute.album(album.id)) {
                                VStack(alignment: .leading, spacing: 0) {
                                    AlbumCover(album: album, cornerRadius: 16, height: 140).padding(.bottom, 6)
                                    Text(album.title).scaledFont(13, weight: .semibold).lineLimit(1)
                                    Text(album.count.formatted()).scaledFont(12).foregroundStyle(Palette.muted)
                                }
                                .frame(width: 112)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }
}

/// "Memories   Shuffle"
struct HomeSectionHeader: View {
    let title: String
    let action: String
    let onAction: () -> Void

    var body: some View {
        HStack {
            Text(title).scaledFont(18, weight: .bold).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action, action: onAction)
                .scaledFont(13, weight: .semibold)
                .foregroundStyle(Palette.muted)
                .frame(minHeight: 44)
                .accessibilityLabel("\(action), \(title)")
        }
        .padding(.horizontal, 16)
    }
}

/// A square photo with a video's length in the corner, for grids without gaps around each photo.
struct PlainThumbnail: View {
    let item: MediaItem

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { AssetImage(asset: item.asset) }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if item.isVideo, item.duration > 0 {
                    Text(Formatting.duration(item.duration))
                        .scaledFont(11, weight: .bold)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                        .padding(.trailing, 6)
                        .padding(.bottom, 5)
                }
            }
            .foregroundStyle(Palette.softWhite)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel(item.isVideo ? "Video" : "Photo")
    }
}

// MARK: - Circles

private struct StoryCircle: View {
    enum Style: Equatable {
        case plain, shuffle
        /// A lime ring that fills, from 0 to 1.
        case progress(Double)
    }

    let label: String
    let item: MediaItem?
    var icon: String? = nil
    var style = Style.plain
    var hasNews = false
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filled = 0.0

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                picture
                    .frame(width: 56, height: 56)
                    .clipShape(Circle())
                    .padding(4)
                    .overlay { ring }
                    .overlay(alignment: .topTrailing) {
                        if hasNews {
                            Circle().fill(Palette.softWhite).frame(width: 10, height: 10)
                                .padding(2)
                                .background(Palette.ink, in: Circle())
                        }
                    }
                Text(label)
                    .scaledFont(11)
                    .foregroundStyle(hasNews || style != .plain ? Palette.softWhite : Palette.muted)
                    .lineLimit(1)
                    // Large text shrinks to fit under its circle.
                    .minimumScaleFactor(0.6)
                    .frame(width: 70)
            }
            .frame(width: 64)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hasNews ? "\(label), new" : label)
    }

    private var picture: some View {
        ZStack {
            Palette.panelRaised
            if let item { AssetImage(asset: item.asset, pointSize: CGSize(width: 64, height: 64)) }
            if style == .shuffle { Palette.ink.opacity(0.45) }
            if let icon, item == nil || style != .plain {
                if case .progress = style {
                    Image(systemName: icon)
                        .font(.system(size: 11))
                        .frame(width: 26, height: 26)
                        .background(Palette.ink.opacity(0.6), in: Circle())
                } else {
                    Image(systemName: icon).font(.system(size: 21, weight: .medium))
                }
            }
        }
        .foregroundStyle(Palette.softWhite)
    }

    @ViewBuilder
    private var ring: some View {
        if case .progress(let progress) = style {
            ZStack {
                Circle().stroke(Palette.panelRaised, lineWidth: 2.5)
                Circle().trim(from: 0, to: filled)
                    .stroke(Palette.lime, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .padding(1.25)
            .task(id: progress) {
                withAnimation(reduceMotion ? nil : .spring(response: 0.7, dampingFraction: 0.7)) { filled = progress }
            }
        } else {
            Circle().strokeBorder(Palette.panelRaised, lineWidth: 1)
        }
    }
}

/// Back to sorting where the user left off. Its ring shows how far through the list that is.
/// Separate from Home, so a swipe in Sort redraws only this.
private struct ContinueCircle: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(AppRouter.self) private var router

    var body: some View {
        let position = router.sortPosition
        StoryCircle(label: "Continue", item: position?.item ?? library.items.first, icon: "play.fill",
                    style: .progress(position?.progress ?? 0)) {
            router.selectedTab = .sort
        }
    }
}

private struct MemoryCard: View {
    let memory: HomeMemory
    let cover: MediaItem?
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            ZStack(alignment: .bottom) {
                Palette.panel
                    .overlay {
                        if let cover { AssetImage(asset: cover.asset, pointSize: CGSize(width: 250, height: 168)) }
                    }
                LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: Palette.ink.opacity(0.88), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                HStack(alignment: .bottom, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(memory.kicker)
                            .scaledFont(11, weight: .bold)
                            .kerning(0.8)
                            .foregroundStyle(Palette.softWhite.opacity(0.75))
                        Text(memory.title).scaledFont(20, weight: .black).kerning(-0.4).padding(.top, 2)
                        if !memory.meta.isEmpty {
                            Text(memory.meta).scaledFont(12).foregroundStyle(Palette.softWhite.opacity(0.75))
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "play.fill")
                        .font(.system(size: 13))
                        .frame(width: 36, height: 36)
                        .background(Palette.softWhite.opacity(0.18), in: Circle())
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
            .foregroundStyle(Palette.softWhite)
            .frame(width: 250, height: 168)
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
