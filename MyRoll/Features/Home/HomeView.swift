import SwiftUI

enum HomeRoute: Hashable {
    case day(Date)
    case recent
    case album(String)
}

/// Home tab. Android equivalent: `HomeTabContent`.
struct HomeView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @AppStorage("profileName") private var profileName = ""
    @State private var viewer: ViewerRequest?
    @State private var memorySeed = 0
    @State private var weeksAgo = 0
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            TabScrollView(tab: .home) {
                VStack(alignment: .leading, spacing: 20) {
                    headerRow
                    LimitedAccessCard()
                    if library.items.isEmpty {
                        EmptyState.noMedia(in: library).padding(.vertical, 60)
                    } else {
                        if let memory = dailyMemory { memoryCard(memory) }
                        WeeklyActivityCard(dates: library.items.compactMap(\.date), weeksAgo: $weeksAgo)
                        recentSection
                    }
                    if library.canUseAlbums { albumsSection }
                }
                .padding(18)
            }
            .scrollIndicators(.hidden)
            .background(Palette.ink)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .day(let date):
                    MediaLibraryScreen(
                        title: date.formatted(.dateTime.day().month(.wide).year()),
                        items: items(on: date),
                        grouped: false
                    )
                case .recent:
                    MediaLibraryScreen(title: "Recently added", items: Array(library.items.prefix(300)))
                case .album(let id):
                    AlbumDetailView(albumID: id)
                }
            }
            .mediaViewer($viewer)
        }
        .tabRoot(.home, path: $path)
    }

    private func items(on date: Date) -> [MediaItem] {
        let calendar = Calendar.current
        return library.items.filter { item in item.date.map { calendar.isDate($0, inSameDayAs: date) } ?? false }
    }

    // MARK: Header

    private var headerRow: some View {
        HStack(spacing: 12) {
            Image("MyRollLogo").resizable().scaledToFit().frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 5) {
                Text(Formatting.greeting(hour: Calendar.current.component(.hour, from: Date()), name: profileName))
                    .scaledFont(20, weight: .bold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 6) {
                    pill("\(library.items.count) items")
                    if library.canUseAlbums { pill("\(library.userAlbums.count) albums") }
                }
            }
            Spacer()
            Button { router.continueSorting() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "play.rectangle.on.rectangle.fill").scaledFont(12)
                    Text("Sort").scaledFont(12, weight: .bold)
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Palette.lime, in: Capsule())
            }
            .accessibilityLabel("Continue sorting")
        }
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .scaledFont(10, weight: .medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Palette.panelRaised, in: Capsule())
    }

    // MARK: Daily memory

    private struct Memory {
        let item: MediaItem
        let subtitle: String
    }

    /// "On this day" from an earlier year if possible; otherwise a favorite (or any item) that changes daily.
    private var dailyMemory: Memory? {
        let items = library.items
        guard !items.isEmpty else { return nil }
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        let onThisDay = items.filter { item in
            guard let date = item.date else { return false }
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return c.month == today.month && c.day == today.day && (c.year ?? 0) < (today.year ?? 0)
        }
        if !onThisDay.isEmpty {
            let item = onThisDay[memorySeed % onThisDay.count]
            let years = (today.year ?? 0) - (item.date.map { calendar.component(.year, from: $0) } ?? 0)
            return Memory(item: item, subtitle: years == 1 ? "1 year ago today" : "\(years) years ago today")
        }
        let favorites = items.filter(\.isFavorite)
        let pool = favorites.isEmpty ? items : favorites
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: now) ?? 0
        let item = pool[(dayOfYear + memorySeed) % pool.count]
        let place = library.albumName(of: item) ?? "Gallery"
        return Memory(item: item, subtitle: "\(favorites.isEmpty ? "From your library" : "Favorite") · \(place)")
    }

    private func memoryCard(_ memory: Memory) -> some View {
        Button {
            viewer = ViewerRequest(items: [memory.item], startID: memory.item.id, title: "Daily memory")
        } label: {
            ZStack(alignment: .bottomLeading) {
                Color.clear.overlay { AssetImage(asset: memory.item.asset, pointSize: CGSize(width: 400, height: 200)) }
                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.4), Palette.ink.opacity(0.87)],
                    startPoint: .top, endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text("✦ DAILY MEMORY")
                        .scaledFont(9, weight: .bold)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Palette.lime, in: Capsule())
                    Text(library.displayName(of: memory.item))
                        .scaledFont(15, weight: .semibold)
                        .lineLimit(1)
                    Text(memory.subtitle).scaledFont(11).foregroundStyle(Palette.muted)
                }
                .padding(14)
            }
            .frame(height: 176)
            .clipShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .task(id: "\(memory.item.id)|\(library.revision)") { await library.loadNames(for: [memory.item]) }
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation { memorySeed += 1 }
            } label: {
                Image(systemName: "shuffle")
                    .scaledFont(13, weight: .semibold)
                    .frame(width: 34, height: 34)
                    .background(Color.black.opacity(0.45), in: Circle())
            }
            .padding(10)
            .accessibilityLabel("Next memory")
        }
    }

    // MARK: Recently added

    @ViewBuilder
    private var recentSection: some View {
        let recent = Array(library.items.prefix(12))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader("Recently added") { NavigationLink("See all", value: HomeRoute.recent) }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 5) {
                        ForEach(recent) { item in
                            MediaThumbnail(item: item)
                                .frame(width: 112, height: 112)
                                .onTapGesture {
                                    viewer = ViewerRequest(items: recent, startID: item.id, title: "Recently added")
                                }
                        }
                    }
                }
            }
        }
    }

    // MARK: Albums

    private var albumsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Albums") {
                Button("See all") { router.selectedTab = .albums }
            }
            if library.userAlbums.isEmpty {
                Text("Your albums will appear here after you organize media.")
                    .scaledFont(12)
                    .foregroundStyle(Palette.muted)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(library.userAlbums.prefix(10)) { album in
                            NavigationLink(value: HomeRoute.album(album.id)) {
                                VStack(spacing: 5) {
                                    AlbumCover(album: album, cornerRadius: 22).frame(width: 72, height: 72)
                                    Text(album.title).scaledFont(11, weight: .medium).lineLimit(1)
                                    Text("\(album.count) items").scaledFont(10).foregroundStyle(Palette.muted)
                                }
                                .frame(width: 76)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func sectionHeader<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack {
            Text(title).scaledFont(18, weight: .semibold)
            Spacer()
            trailing()
                .scaledFont(13, weight: .semibold)
                .foregroundStyle(Palette.lime)
        }
    }
}

struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 3) {
            Text(value).scaledFont(18, weight: .semibold).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).scaledFont(11).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 15))
    }
}

/// Rolling 7-day activity with week navigation; tapping a day opens it. Android `WeeklyGalleryActivity`.
private struct WeeklyActivityCard: View {
    let dates: [Date]
    @Binding var weeksAgo: Int

    var body: some View {
        let calendar = Calendar.current
        let window = Timeline.week(endingDaysAgo: weeksAgo * 7, calendar: calendar)
        let days = Timeline.dailyCounts(dates: dates, weekStart: window.start, calendar: calendar)
        let maxCount = max(days.map(\.count).max() ?? 0, 1)
        let total = days.reduce(0) { $0 + $1.count }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                navButton("chevron.left", enabled: true) { weeksAgo += 1 }
                    .accessibilityLabel("Previous week")
                Spacer()
                VStack(spacing: 2) {
                    Text(Timeline.weekTitle(weeksAgo: weeksAgo, start: window.start, end: window.end))
                        .scaledFont(15, weight: .semibold)
                    Text("Tap a day to open those photos and videos")
                        .scaledFont(10)
                        .foregroundStyle(Palette.muted)
                }
                Spacer()
                navButton("chevron.right", enabled: weeksAgo > 0) { weeksAgo = max(0, weeksAgo - 1) }
                    .accessibilityLabel("Next week")
                Text("\(total)")
                    .scaledFont(21, weight: .semibold)
                    .foregroundStyle(Palette.lime)
                    .frame(minWidth: 30, alignment: .trailing)
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(days) { day in
                    let barView = VStack(spacing: 5) {
                        Text(day.count > 0 ? "\(day.count)" : "-")
                            .scaledFont(10, weight: .semibold)
                            .foregroundStyle(day.count > 0 ? Palette.lime : Palette.muted.opacity(0.35))
                        RoundedRectangle(cornerRadius: 8)
                            .fill(day.count > 0 ? Palette.lime : Palette.panelRaised)
                            .frame(height: 88 * (day.count > 0 ? max(0.18, CGFloat(day.count) / CGFloat(maxCount)) : 0.08))
                        Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .scaledFont(10, weight: day.count > 0 ? .semibold : .regular)
                            .foregroundStyle(day.count > 0 ? Palette.softWhite : Palette.muted)
                    }
                    .frame(maxWidth: .infinity)
                    if day.count > 0 {
                        NavigationLink(value: HomeRoute.day(day.date)) { barView }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(day.count) items on \(day.date.formatted(.dateTime.weekday(.wide)))")
                    } else {
                        barView
                    }
                }
            }
            .frame(height: 122, alignment: .bottom)
        }
        .padding(16)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 19))
    }

    private func navButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .scaledFont(13, weight: .semibold)
                .foregroundStyle(enabled ? Palette.softWhite : Palette.panelRaised)
                .frame(width: 30, height: 30)
                .background(Palette.panelRaised.opacity(enabled ? 1 : 0.4), in: Circle())
        }
        .disabled(!enabled)
    }
}
