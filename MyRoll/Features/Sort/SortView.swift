import SwiftUI

/// Sort tab: a grid of everything; tap any item to sort full screen.
struct SortView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @AppStorage("sortFilter") private var filterRaw = MediaFilter.all.rawValue
    @AppStorage("sortOrder") private var orderRaw = MediaSortOrder.newest.rawValue
    @AppStorage("lastSortedID") private var lastSortedID = ""
    @State private var viewer: ViewerRequest?

    private var filter: MediaFilter { MediaFilter(rawValue: filterRaw) ?? .all }
    private var order: MediaSortOrder { MediaSortOrder(rawValue: orderRaw) ?? .newest }
    private var visible: [MediaItem] { order.apply(filter.apply(library.items)) }

    var body: some View {
        NavigationStack {
            let items = visible
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    filterChips
                    startCard(items: items)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)

                if items.isEmpty {
                    EmptyState(
                        icon: "photo",
                        title: "No media to show",
                        message: "Try another filter, or update which photos and videos MyRoll can see.",
                        actionTitle: "Refresh gallery"
                    ) { library.reload() }
                    .padding(.top, 50)
                } else {
                    MediaGrid(items: items) { item in
                        viewer = ViewerRequest(items: items, startID: item.id, rememberPosition: true)
                    }
                }
            }
            .refreshable { library.reload() }
            .background(Palette.ink)
            .navigationTitle("Sort")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("Order", selection: $orderRaw) {
                            ForEach(MediaSortOrder.allCases) { order in
                                Text(order.rawValue).tag(order.rawValue)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle")
                    }
                    .accessibilityLabel("Sort order")
                }
            }
            .mediaViewer($viewer)
            .onAppear { handleResumeRequest() }
            .onChange(of: router.resumeSortRequested) { handleResumeRequest() }
        }
    }

    private var filterChips: some View {
        HStack(spacing: 8) {
            ForEach(MediaFilter.allCases) { option in
                let selected = option == filter
                Button {
                    filterRaw = option.rawValue
                } label: {
                    Text(option.rawValue)
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .foregroundStyle(selected ? Palette.limeDeep : Palette.softWhite)
                        .background(selected ? Palette.lime : Palette.panelRaised, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private func startCard(items: [MediaItem]) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(items.count) to sort").font(.system(size: 17, weight: .semibold))
                Text("Swipe up and down to browse, left to Trash.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            Button {
                openResume(items: items)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Palette.limeDeep)
                    .frame(width: 46, height: 46)
                    .background(Palette.lime, in: Circle())
            }
            .disabled(items.isEmpty)
            .accessibilityLabel("Start sorting")
        }
        .card()
    }

    private func handleResumeRequest() {
        guard router.resumeSortRequested else { return }
        router.resumeSortRequested = false
        openResume(items: visible)
    }

    private func openResume(items: [MediaItem]) {
        guard !items.isEmpty else { return }
        let start = items.contains { $0.id == lastSortedID } ? lastSortedID : items.first?.id
        viewer = ViewerRequest(items: items, startID: start, rememberPosition: true)
    }
}
