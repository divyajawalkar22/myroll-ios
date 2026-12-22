import SwiftUI

private enum SearchRoute: Hashable {
    case month(year: Int, month: Int)
    case day(year: Int, month: Int, day: Int)
}

/// Media indexed by year / month / day for the Timeline and Date browsers.
private struct CalendarIndex {
    var years: [Int] = []
    var byMonth: [Int: [MediaItem]] = [:]   // key: year * 100 + month
    var byDay: [Int: [MediaItem]] = [:]     // key: year * 10000 + month * 100 + day

    init() {}

    init(_ items: [MediaItem], calendar: Calendar = .current) {
        var yearSet = Set<Int>()
        for item in items {
            guard let date = item.date else { continue }
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            guard let y = c.year, let m = c.month, let d = c.day else { continue }
            yearSet.insert(y)
            byMonth[y * 100 + m, default: []].append(item)
            byDay[y * 10000 + m * 100 + d, default: []].append(item)
        }
        years = yearSet.sorted(by: >)
    }

    func months(in year: Int) -> [Int] { (1...12).reversed().filter { byMonth[year * 100 + $0] != nil } }
    func days(in year: Int, month: Int) -> [Int] { (1...31).reversed().filter { byDay[year * 10000 + month * 100 + $0] != nil } }
}

/// Search tab. Android equivalent: `SearchTabContent`.
struct SearchView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(AppRouter.self) private var router
    @AppStorage("searchMode") private var mode = "timeline"
    @State private var query = ""
    @State private var results: [MediaItem] = []
    @State private var index = CalendarIndex()
    @State private var selectedYear: Int?
    @State private var selectedMonth: Int?
    @State private var viewer: ViewerRequest?
    @State private var noSelection: Set<String> = []
    @FocusState private var fieldFocused: Bool
    @State private var path = NavigationPath()

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 12) {
                searchField
                if library.items.isEmpty {
                    EmptyState.noMedia(in: library).padding(.top, 60)
                    Spacer()
                } else if trimmed.isEmpty {
                    browse
                } else {
                    resultsView
                }
            }
            .background(Palette.ink)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SearchRoute.self) { route in
                switch route {
                case let .month(year, month):
                    MediaLibraryScreen(title: monthTitle(year, month), items: index.byMonth[year * 100 + month] ?? [])
                case let .day(year, month, day):
                    MediaLibraryScreen(title: dayTitle(year, month, day),
                                       items: index.byDay[year * 10000 + month * 100 + day] ?? [], grouped: false)
                }
            }
            .mediaViewer($viewer)
        }
        .tabRoot(.search, path: $path)
        .task(id: library.revision) {
            index = CalendarIndex(library.items)
            if selectedYear == nil || !(index.years.contains(selectedYear ?? 0)) { selectedYear = index.years.first }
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

    // MARK: Search

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted)
            TextField("Search your gallery", text: $query)
                .focused($fieldFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.muted)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 15))
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// Matches file names, album names and private tags (case-insensitive), like Android.
    private func search(_ text: String) async -> [MediaItem] {
        var ids = metadata.itemIDs(withTagMatching: text)
        for (id, name) in library.fileNames where name.localizedCaseInsensitiveContains(text) { ids.insert(id) }
        let albums = (library.userAlbums + library.sharedAlbums).filter { $0.title.localizedCaseInsensitiveContains(text) }
        var extra: [MediaItem] = []
        for album in albums {
            for item in await library.loadItems(in: album) where !ids.contains(item.id) {
                if library.itemsByID[item.id] != nil { ids.insert(item.id) } else { extra.append(item) }
            }
        }
        return library.items.filter { ids.contains($0.id) } + extra
    }

    private var resultsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if results.isEmpty {
                    Text(!library.hasAllFileNames
                         ? "Getting file names ready…"
                         : "No matches. Try a file name, an album, or a tag you’ve added.")
                        .scaledFont(13)
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 16)
                        .padding(.top, 20)
                } else {
                    Text("\(results.count) match\(results.count == 1 ? "" : "es")")
                        .scaledFont(12)
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 16)
                    MediaGrid(items: results, selection: $noSelection, grouped: false) { item in
                        viewer = ViewerRequest(items: results, startID: item.id, title: "Search")
                    }
                }
            }
            .hidesTabBarOnScroll()
        }
        .scrollDismissesKeyboard(.immediately)
    }

    // MARK: Browse

    private var browse: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                modeChip("Timeline", value: "timeline")
                modeChip("Date", value: "date")
            }
            .padding(4)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 24))
            .padding(.horizontal, 16)

            LimitedAccessCard().padding(.horizontal, 16)

            if index.years.isEmpty {
                // The calendar is still being built.
                Spacer()
            } else {
                HStack(alignment: .top, spacing: 10) {
                    rail
                    ScrollView {
                        tiles.padding(.bottom, 20).hidesTabBarOnScroll()
                    }
                    .scrollIndicators(.hidden)
                }
                .padding(.horizontal, 12)
            }
        }
    }

    private func modeChip(_ title: String, value: String) -> some View {
        let selected = mode == value
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { mode = value }
        } label: {
            Text(title)
                .scaledFont(13, weight: .semibold)
                .foregroundStyle(selected ? Palette.softWhite : Palette.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(selected ? Palette.panelRaised : .clear, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    private var year: Int { selectedYear ?? index.years.first ?? Calendar.current.component(.year, from: Date()) }

    private var rail: some View {
        ScrollView {
            VStack(spacing: 6) {
                if mode == "timeline" {
                    ForEach(index.years, id: \.self) { y in
                        railPill(String(y), selected: y == year) { selectedYear = y }
                    }
                } else {
                    let months = index.months(in: year)
                    ForEach(months, id: \.self) { m in
                        railPill(shortMonth(m), selected: m == (selectedMonth ?? months.first)) { selectedMonth = m }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(width: mode == "timeline" ? 58 : 58)
    }

    private func railPill(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .scaledFont(12, weight: selected ? .bold : .medium)
                .foregroundStyle(selected ? Palette.ink : Palette.softWhite)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(selected ? Palette.lime : Palette.panel, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var tiles: some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        if mode == "timeline" {
            let months = index.months(in: year)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(months, id: \.self) { m in
                    let items = index.byMonth[year * 100 + m] ?? []
                    NavigationLink(value: SearchRoute.month(year: year, month: m)) {
                        DateTile(label: shortMonth(m), count: items.count, cover: items.first)
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            let months = index.months(in: year)
            if let month = selectedMonth.flatMap({ months.contains($0) ? $0 : nil }) ?? months.first {
                let days = index.days(in: year, month: month)
                if days.isEmpty {
                    Text("No photos for this month.").scaledFont(13).foregroundStyle(Palette.muted)
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(days, id: \.self) { d in
                            let items = index.byDay[year * 10000 + month * 100 + d] ?? []
                            NavigationLink(value: SearchRoute.day(year: year, month: month, day: d)) {
                                DateTile(label: "\(d)", count: items.count, cover: items.first)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: Labels

    private func date(_ year: Int, _ month: Int, _ day: Int = 1) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }

    private func shortMonth(_ month: Int) -> String {
        date(2000, month).formatted(.dateTime.month(.abbreviated))
    }

    private func monthTitle(_ year: Int, _ month: Int) -> String {
        date(year, month).formatted(.dateTime.month(.wide).year())
    }

    private func dayTitle(_ year: Int, _ month: Int, _ day: Int) -> String {
        date(year, month, day).formatted(.dateTime.day().month(.abbreviated).year())
    }
}

/// 122pt cover tile with a big label (Android `SearchDateTile`).
private struct DateTile: View {
    let label: String
    let count: Int
    let cover: MediaItem?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear.overlay {
                if let cover { AssetImage(asset: cover.asset, pointSize: CGSize(width: 200, height: 122)) } else { Palette.panelRaised }
            }
            LinearGradient(colors: [.clear, Palette.ink.opacity(0.87)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).scaledFont(17, weight: .bold)
                Text("\(count) item\(count == 1 ? "" : "s")").scaledFont(11).foregroundStyle(Palette.muted)
            }
            .padding(10)
        }
        .frame(height: 122)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(Palette.softWhite)
    }
}
