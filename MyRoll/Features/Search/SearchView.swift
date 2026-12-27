import SwiftUI

private enum SearchRoute: Hashable {
    case month(Int)
    case day(Date)
    case tag(String), album(String)
    case favorites, videos
}

private struct TagCount: Identifiable {
    let name: String
    let count: Int
    var id: String { name }
}

/// Search tab: a timeline of every month, a calendar, and search by tag, album or file name.
/// Android equivalent: `SearchTabContent`.
struct SearchView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(AppRouter.self) private var router
    @State private var query = ""
    @State private var results: [MediaItem] = []
    /// Nil until the library has been sorted by date.
    @State private var calendar: MediaCalendar<MediaItem>?
    @State private var showCalendar = false
    @State private var viewer: ViewerRequest?
    @State private var noSelection: Set<String> = []
    @FocusState private var fieldFocused: Bool
    @State private var path = NavigationPath()

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    searchField
                    calendarButton
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                chips
                LimitedAccessCard().padding(.horizontal, 16).padding(.top, 12)
                Spacer().frame(height: 8)

                if library.items.isEmpty {
                    EmptyState.noMedia(in: library).padding(.top, 60)
                    Spacer()
                } else if !trimmed.isEmpty {
                    resultsView
                } else if let calendar {
                    if calendar.years.isEmpty {
                        note("Add photos to your phone to explore the timeline.")
                        Spacer()
                    } else {
                        TimelineList(years: calendar.years) { path.append(SearchRoute.month($0)) }
                    }
                } else {
                    Spacer()
                }
            }
            .background(Palette.ink)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SearchRoute.self) { destination($0) }
            .mediaViewer($viewer)
            .sheet(isPresented: $showCalendar) {
                if let calendar, !calendar.years.isEmpty {
                    CalendarSheet(calendar: calendar) { day in
                        showCalendar = false
                        path.append(SearchRoute.day(day))
                    }
                }
            }
        }
        .tabRoot(.search, path: $path)
        .task(id: library.revision) {
            let sorted = await MediaCalendar<MediaItem>.make(library.items)
            if !Task.isCancelled { calendar = sorted }
        }
        .task(id: "\(trimmed)|\(library.revision)|\(library.fileNames.count)") {
            guard !trimmed.isEmpty else { results = []; return }
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            let found = await search(trimmed)
            if !Task.isCancelled { results = found }
        }
        // Every tab is created at launch, so this waits until Search is really open.
        .task(id: router.selectedTab == .search ? library.revision : -1) {
            guard router.selectedTab == .search else { return }
            await library.loadAllFileNames()
        }
    }

    // MARK: Lists

    @ViewBuilder
    private func destination(_ route: SearchRoute) -> some View {
        switch route {
        case .month(let key):
            let month = calendar?.month(key)
            MediaLibraryScreen(title: DateText.month(key / 12, key % 12 + 1), items: month?.items ?? [])
        case .day(let day):
            let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
            MediaLibraryScreen(title: DateText.day(day),
                               items: calendar?.days[MediaCalendar<MediaItem>.dayKey(c.year ?? 0, c.month ?? 0, c.day ?? 0)] ?? [])
        case .tag(let tag):
            MediaLibraryScreen(title: tag, items: library.items.filter { metadata.tags(for: $0.id).contains(tag) })
        case .album(let id): AlbumDetailView(albumID: id)
        case .favorites: MediaLibraryScreen(title: "Favorites", items: library.favorites)
        case .videos: MediaLibraryScreen(title: "Videos", items: library.items.filter(\.isVideo))
        }
    }

    // MARK: Field and chips

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted)
            TextField("", text: $query, prompt: Text("Tags, albums, file names").foregroundStyle(Palette.muted))
                .focused($fieldFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityLabel("Search tags, albums and file names")
                .accessibilityIdentifier("search-field")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark").scaledFont(13, weight: .semibold).foregroundStyle(Palette.muted).frame(width: 34, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Clear search")
            }
        }
        .scaledFont(14)
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(minHeight: 44)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private var calendarButton: some View {
        let isReady = calendar?.years.isEmpty == false
        return Button {
            fieldFocused = false
            showCalendar = true
        } label: {
            Image(systemName: "calendar")
                .scaledFont(17)
                .foregroundStyle(isReady ? Palette.softWhite : Palette.muted)
                .frame(width: 44, height: 44)
                .background(Palette.panel, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isReady)
        .accessibilityLabel("Browse by date")
        .accessibilityIdentifier("search-calendar")
    }

    /// Every tag in use on items that aren't in Trash, most used first.
    private var tags: [TagCount] {
        var counts: [String: Int] = [:]
        for (id, tags) in metadata.tagsByItem where library.itemsByID[id] != nil && !library.isTrashed(id) {
            for tag in tags { counts[tag, default: 0] += 1 }
        }
        return counts.map { TagCount(name: $0.key, count: $0.value) }.sorted { ($1.count, $0.name) < ($0.count, $1.name) }
    }

    @ViewBuilder
    private var chips: some View {
        let tags = self.tags
        let hasFavorites = library.items.contains(where: \.isFavorite), hasVideos = library.items.contains(where: \.isVideo)
        if !tags.isEmpty || hasFavorites || hasVideos {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags) { tag in
                        chip(tag.name, icon: "tag", tint: Palette.lime) { query = tag.name }
                    }
                    if hasFavorites { chip("Favorites", icon: "heart", tint: Palette.softWhite) { path.append(SearchRoute.favorites) } }
                    if hasVideos { chip("Videos", icon: "play.circle", tint: Palette.softWhite) { path.append(SearchRoute.videos) } }
                }
                .padding(.horizontal, 16)
            }
            .padding(.top, 12)
        }
    }

    private func chip(_ title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(tint)
                Text(title).fontWeight(.semibold).lineLimit(1)
            }
            .scaledFont(12)
            .foregroundStyle(Palette.softWhite)
            .padding(.horizontal, 12)
            .frame(minHeight: 30)
            .background(Palette.panel, in: Capsule())
            .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .scaledFont(13)
            .foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
    }

    // MARK: Results

    /// Matches file names, album names and private tags (case-insensitive), like Android.
    private func search(_ text: String) async -> [MediaItem] {
        var ids = metadata.itemIDs(withTagMatching: text).union(metadata.itemIDs(withTitleMatching: text))
        for (id, name) in library.fileNames where name.localizedCaseInsensitiveContains(text) { ids.insert(id) }
        var extra: [MediaItem] = []
        for album in albums(matching: text) {
            for item in await library.loadItems(in: album) where !ids.contains(item.id) {
                if library.itemsByID[item.id] != nil { ids.insert(item.id) } else { extra.append(item) }
            }
        }
        return library.items.filter { ids.contains($0.id) } + extra
    }

    private func albums(matching text: String) -> [MediaAlbum] {
        (library.userAlbums + library.sharedAlbums)
            .filter { $0.title.localizedCaseInsensitiveContains(text) }
            .sorted { $0.count > $1.count }
    }

    private var resultsView: some View {
        let tags = self.tags.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
        let albums = albums(matching: trimmed)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(tags) { tag in
                    resultRow(tag.name, "Tag · \(tag.count) \(tag.count == 1 ? "photo" : "photos")", .tag(tag.name)) {
                        Image(systemName: "tag")
                            .scaledFont(19)
                            .foregroundStyle(Palette.lime)
                            .frame(width: 48, height: 48)
                            .background(Palette.panel, in: Circle())
                    }
                }
                ForEach(albums) { album in
                    resultRow(album.title, "Album · \(album.count) \(album.count == 1 ? "item" : "items")", .album(album.id)) {
                        AlbumCover(album: album, cornerRadius: 12).frame(width: 48, height: 48)
                    }
                }
                if !results.isEmpty {
                    Text("PHOTOS · \(results.count)")
                        .scaledFont(11, weight: .bold)
                        .kerning(1)
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                        .padding(.bottom, 6)
                    MediaGrid(items: results, selection: $noSelection, grouped: false) { item in
                        viewer = ViewerRequest(items: results, startID: item.id, title: "Search")
                    }
                    .padding(.horizontal, 10)
                } else if !library.hasAllFileNames {
                    note("Getting file names ready…")
                } else if tags.isEmpty && albums.isEmpty {
                    note("No matches. Try a file name or a tag you’ve added.")
                }
            }
            .hidesTabBarOnScroll()
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func resultRow<Leading: View>(
        _ title: String, _ subtitle: String, _ route: SearchRoute, @ViewBuilder leading: () -> Leading
    ) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 12) {
                leading()
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).scaledFont(15, weight: .heavy).foregroundStyle(Palette.softWhite)
                    Text(subtitle).scaledFont(12).foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Timeline

/// Every year with its months, newest first, and a rail on the right to jump between years.
private struct TimelineList: View {
    typealias Year = MediaCalendar<MediaItem>.Year
    typealias Month = MediaCalendar<MediaItem>.Month

    /// A year's heading, or up to three month tiles.
    private struct Row: Identifiable {
        let id: String
        let year: Int
        var count: Int? = nil
        var months: [Month] = []
    }

    let years: [Year]
    let onOpen: (Int) -> Void

    @Environment(AppRouter.self) private var router
    @State private var topRow: String?

    private var rows: [Row] {
        var rows: [Row] = []
        for year in years {
            rows.append(Row(id: Self.headingID(year.year), year: year.year, count: year.count))
            for start in stride(from: 0, to: year.months.count, by: 3) {
                let months = Array(year.months[start..<min(start + 3, year.months.count)])
                rows.append(Row(id: "m\(months[0].id)", year: year.year, months: months))
            }
        }
        return rows
    }

    private static func headingID(_ year: Int) -> String { "y\(year)" }

    var body: some View {
        let rows = self.rows
        let current = rows.first { $0.id == topRow }?.year ?? years.first?.year ?? 0
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                    if let count = row.count { heading(row.year, count) } else { tiles(row.months) }
                }
            }
            .scrollTargetLayout()
            .padding(.leading, 16)
            .padding(.trailing, years.count > 1 ? 0 : 16)
            .padding(.bottom, 24)
            .hidesTabBarOnScroll()
        }
        .scrollIndicators(.hidden)
        .scrollPosition(id: $topRow, anchor: .top)
        .padding(.trailing, years.count > 1 ? 38 : 0)
        .overlay(alignment: .trailing) {
            if years.count > 1 {
                YearRail(years: years.map(\.year), current: current) { year, animated in
                    withAnimation(animated ? .easeInOut(duration: 0.3) : nil) { topRow = Self.headingID(year) }
                }
                .padding(.trailing, 6)
                .padding(.top, 6)
                .padding(.bottom, 16)
            }
        }
        .onChange(of: router.retaps[.search]) {
            withAnimation { topRow = years.first.map { Self.headingID($0.year) } }
        }
    }

    private func heading(_ year: Int, _ count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(String(year)).scaledFont(28, weight: .black).kerning(-1)
            Text("\(count.formatted()) photos & videos").scaledFont(12).foregroundStyle(Palette.muted)
        }
        .padding(.top, 14)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func tiles(_ months: [Month]) -> some View {
        HStack(spacing: 6) {
            ForEach(months) { month in
                Button { onOpen(month.id) } label: { tile(month) }.buttonStyle(.plain)
            }
            ForEach(months.count..<3, id: \.self) { _ in Color.clear.aspectRatio(1, contentMode: .fit) }
        }
        .padding(.bottom, 6)
    }

    private func tile(_ month: Month) -> some View {
        Palette.panel
            .aspectRatio(1, contentMode: .fit)
            .overlay { if let cover = month.items.first { AssetImage(asset: cover.asset) } }
            .overlay(alignment: .bottom) {
                HStack(alignment: .firstTextBaseline) {
                    Text(DateText.shortMonth(month.month)).scaledFont(13, weight: .heavy)
                    Spacer(minLength: 0)
                    Text("\(month.items.count)").scaledFont(10, weight: .bold).opacity(0.85)
                }
                .lineLimit(1)
                .foregroundStyle(Palette.softWhite)
                .shadow(color: .black.opacity(0.8), radius: 5, y: 1)
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel("\(DateText.month(month.year, month.month)), \(month.items.count) items")
    }
}

/// Tap or drag to jump to a year.
private struct YearRail: View {
    let years: [Int]
    let current: Int
    let onJump: (_ year: Int, _ animated: Bool) -> Void

    @State private var draggedYear: Int?

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ForEach(years, id: \.self) { year in
                    if year != years.first { Spacer(minLength: 0) }
                    Text(String(format: "%02d", year % 100))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(year == current ? Palette.ink : Palette.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .background(year == current ? Palette.softWhite : .clear, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .frame(width: 32)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard hypot(value.translation.width, value.translation.height) > 6 || draggedYear != nil else { return }
                        let year = yearAt(value.location.y, height: geo.size.height)
                        guard year != draggedYear else { return }
                        draggedYear = year
                        Haptics.tick()
                        onJump(year, false)
                    }
                    .onEnded { value in
                        if draggedYear == nil { onJump(yearAt(value.location.y, height: geo.size.height), true) }
                        draggedYear = nil
                    }
            )
        }
        .frame(width: 32)
        .accessibilityElement()
        .accessibilityLabel("Year scroller")
        .accessibilityValue(String(current))
        .accessibilityAdjustableAction { direction in
            guard let index = years.firstIndex(of: current) else { return }
            let next = direction == .increment ? index - 1 : index + 1
            if years.indices.contains(next) { onJump(years[next], true) }
        }
    }

    private func yearAt(_ y: CGFloat, height: CGFloat) -> Int {
        years[min(max(Int(y / max(height, 1) * CGFloat(years.count)), 0), years.count - 1)]
    }
}

// MARK: - Calendar

/// One month at a time, with the newest photo of each day. Android equivalent: `CalendarSheet`.
private struct CalendarSheet: View {
    let calendar: MediaCalendar<MediaItem>
    let onOpenDay: (Date) -> Void

    /// Months counted from year 0, so the next one is always one more.
    @State private var shown: Int?

    private var newest: Int { calendar.months.first?.id ?? 0 }
    private var oldest: Int { calendar.months.last?.id ?? 0 }

    var body: some View {
        let key = shown ?? newest
        let year = key / 12, month = key % 12 + 1
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(DateText.month(year, month)).scaledFont(20, weight: .heavy).accessibilityAddTraits(.isHeader)
                    Spacer()
                    arrow("chevron.left", label: "Previous month", isEnabled: key > oldest) { shown = key - 1 }
                    arrow("chevron.right", label: "Next month", isEnabled: key < newest) { shown = key + 1 }
                }
                if calendar.years.count > 1 { yearChips(selected: year).padding(.top, 8) }
                weekdays.padding(.top, 14).padding(.bottom, 6)
                days(year, month)
            }
            .padding(.horizontal, 16)
            .padding(.top, 24)
            .padding(.bottom, 24)
        }
        .foregroundStyle(Palette.softWhite)
        .presentationDetents([.fraction(0.75), .large])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
    }

    private func arrow(_ icon: String, label: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .scaledFont(16, weight: .semibold)
                .foregroundStyle(isEnabled ? Palette.softWhite : Palette.muted.opacity(0.4))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    private func yearChips(selected: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(calendar.years) { year in
                    // Jumps to the newest month with photos in that year.
                    Button { shown = year.months.first?.id } label: {
                        Text(String(year.year))
                            .scaledFont(12, weight: .bold)
                            .foregroundStyle(year.year == selected ? Palette.ink : Palette.softWhite)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 30)
                            .background(year.year == selected ? Palette.softWhite : Palette.panelRaised, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(year.year == selected ? .isSelected : [])
                }
            }
        }
    }

    private var weekdays: some View {
        let names = Calendar.current.veryShortStandaloneWeekdaySymbols
        let first = Calendar.current.firstWeekday - 1
        return HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                Text(names[(index + first) % 7])
                    .scaledFont(11, weight: .bold)
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private func days(_ year: Int, _ month: Int) -> some View {
        let system = Calendar.current
        let first = DateText.date(year, month)
        let leading = (system.component(.weekday, from: first) - system.firstWeekday + 7) % 7
        let count = system.range(of: .day, in: .month, for: first)?.count ?? 30
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(0..<(leading + count), id: \.self) { cell in
                if cell < leading {
                    Color.clear.aspectRatio(1, contentMode: .fit)
                } else {
                    dayCell(year, month, cell - leading + 1)
                }
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ year: Int, _ month: Int, _ day: Int) -> some View {
        let items = calendar.days[MediaCalendar<MediaItem>.dayKey(year, month, day)] ?? []
        if let cover = items.first {
            Button { onOpenDay(DateText.date(year, month, day)) } label: {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { AssetImage(asset: cover.asset, pointSize: CGSize(width: 56, height: 56)).opacity(0.75) }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        Text("\(day)").scaledFont(13, weight: .heavy).foregroundStyle(.white).shadow(color: .black.opacity(0.8), radius: 5, y: 1)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(day) \(DateText.month(year, month)), \(items.count) items")
        } else {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { Text("\(day)").scaledFont(13, weight: .medium).foregroundStyle(Palette.muted) }
        }
    }
}
