import SwiftUI

/// Full-screen sorter. Android equivalent: the full-screen part of `SortScreen` + `MediaStage`.
/// Swipe up/down to browse, swipe left to send to MyRoll Trash, tap to hide controls.
struct MediaViewer: View {
    let request: ViewerRequest

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lastSortedID") private var lastSortedID = ""

    @State private var list: [MediaItem]
    @State private var currentID: String?
    @State private var showChrome = true
    @State private var dragX: CGFloat = 0
    @State private var showAlbumPicker = false
    @State private var toast: Toast?
    @State private var shareItem: ShareItem?
    @State private var isSharing = false
    @State private var errorMessage: String?
    @State private var fileName = ""
    @State private var favoriteOverrides: [String: Bool] = [:]

    init(request: ViewerRequest) {
        self.request = request
        _list = State(initialValue: request.items)
        _currentID = State(initialValue: request.startID ?? request.items.first?.id)
    }

    private var currentIndex: Int? { list.firstIndex { $0.id == currentID } }
    private var currentItem: MediaItem? { currentIndex.map { library.current(list[$0]) } }

    private func isFavorite(_ item: MediaItem) -> Bool { favoriteOverrides[item.id] ?? item.isFavorite }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            pager
            if showChrome { chrome.transition(.opacity) }
            if let toast {
                VStack {
                    Spacer()
                    ToastView(toast: toast) { withAnimation { self.toast = nil } }
                        .padding(.bottom, showChrome ? 150 : 40)
                }
            }
        }
        .statusBarHidden(!showChrome)
        .onAppear { loadFileName() }
        .onChange(of: currentID) {
            if request.rememberPosition, let currentID { lastSortedID = currentID }
            dragX = 0
            loadFileName()
        }
        .task(id: toast?.id) {
            guard toast != nil else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { withAnimation { toast = nil } }
        }
        .sheet(isPresented: $showAlbumPicker) {
            AlbumPickerSheet(excluding: request.sourceAlbum) { album in move(to: album) }
                .environment(library)
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url]).ignoresSafeArea()
        }
        .errorAlert($errorMessage)
    }

    // MARK: Pager

    private var pager: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(list) { item in
                        page(for: item)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(item.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $currentID)
            .scrollIndicators(.hidden)
            .ignoresSafeArea()
            .simultaneousGesture(swipeToTrash)
            .onAppear {
                if let start = currentID { proxy.scrollTo(start, anchor: .top) }
            }
        }
    }

    private func page(for item: MediaItem) -> some View {
        let isCurrent = item.id == currentID
        return ZStack {
            if item.isVideo {
                AssetVideoPlayer(asset: item.asset, isActive: isCurrent)
            } else {
                AssetImage(asset: item.asset, contentMode: .fit, pointSize: nil)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .offset(x: isCurrent ? dragX : 0)
        .rotationEffect(.degrees(isCurrent ? Double(dragX / 40) : 0))
        .overlay(alignment: .trailing) {
            if isCurrent && dragX < -30 {
                Label("Trash", systemImage: "trash")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.danger)
                    .padding(14)
                    .background(.black.opacity(0.6), in: Capsule())
                    .padding(.trailing, 20)
                    .opacity(Double(min(1, -dragX / 110)))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) { showChrome.toggle() }
        }
    }

    private var swipeToTrash: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if dx < 0 && abs(dx) > abs(dy) * 1.4 { dragX = dx }
            }
            .onEnded { value in
                let dx = min(value.translation.width, value.predictedEndTranslation.width)
                let dy = value.translation.height
                if dx < -120 && abs(value.translation.width) > abs(dy) * 1.4 {
                    trashCurrent()
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragX = 0 }
                }
            }
    }

    // MARK: Chrome

    private var chrome: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .background(.black.opacity(0.45), in: Circle())
                }
                .accessibilityLabel("Close")
                Spacer()
                if let index = currentIndex {
                    Text("\(index + 1) of \(list.count)")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.45), in: Capsule())
                }
                Spacer()
                Color.clear.frame(width: 40, height: 40)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()

            if let item = currentItem {
                VStack(alignment: .leading, spacing: 3) {
                    Text(fileName).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(detailLine(item)).font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
                .shadow(color: .black.opacity(0.8), radius: 4)
            }

            actionBar
        }
        .foregroundStyle(Palette.softWhite)
    }

    private func detailLine(_ item: MediaItem) -> String {
        var parts = [Formatting.date(item.date)]
        if item.isVideo { parts.append(Formatting.duration(item.duration)) }
        parts.append("\(item.asset.pixelWidth)×\(item.asset.pixelHeight)")
        return parts.joined(separator: "  ·  ")
    }

    private var actionBar: some View {
        let favorite = currentItem.map { isFavorite($0) } ?? false
        return HStack(spacing: 0) {
            ActionButton(icon: favorite ? "heart.fill" : "heart", title: "Favorite", tint: favorite ? Palette.lime : Palette.softWhite) {
                toggleFavorite()
            }
            Menu {
                Section("Recent albums") {
                    ForEach(library.recentAlbums.filter { $0.id != request.sourceAlbum?.id }) { album in
                        Button(album.title, systemImage: "folder") { move(to: album) }
                    }
                }
                Button("All albums…", systemImage: "rectangle.stack") { showAlbumPicker = true }
            } label: {
                ActionLabel(icon: "folder", title: "Move", tint: Palette.softWhite)
            } primaryAction: {
                showAlbumPicker = true
            }
            .frame(maxWidth: .infinity)
            ActionButton(icon: "square.and.arrow.up", title: isSharing ? "Preparing…" : "Share", tint: Palette.softWhite) {
                share()
            }
            .disabled(isSharing)
            ActionButton(icon: "trash", title: "Trash", tint: Palette.softWhite) {
                trashCurrent()
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(.black.opacity(0.55))
    }

    // MARK: Actions

    private func trashCurrent() {
        guard let index = currentIndex else { return }
        let item = list[index]
        library.moveToTrash([item])
        removeFromList(at: index)
        toast = Toast(message: "Moved to MyRoll Trash") {
            library.restore([item])
            reinsert(item, at: index)
        }
    }

    private func removeFromList(at index: Int) {
        let nextID: String?
        if list.indices.contains(index + 1) {
            nextID = list[index + 1].id
        } else if index > 0 {
            nextID = list[index - 1].id
        } else {
            nextID = nil
        }
        withAnimation(.easeOut(duration: 0.2)) {
            list.remove(at: index)
            currentID = nextID
            dragX = 0
        }
        if list.isEmpty { dismiss() }
    }

    private func reinsert(_ item: MediaItem, at index: Int) {
        guard !list.contains(where: { $0.id == item.id }) else { return }
        list.insert(item, at: min(index, list.count))
        currentID = item.id
    }

    private func toggleFavorite() {
        guard let item = currentItem else { return }
        let newValue = !isFavorite(item)
        favoriteOverrides[item.id] = newValue
        Task {
            do {
                try await library.setFavorite(item, newValue)
            } catch {
                favoriteOverrides[item.id] = !newValue
                errorMessage = "Couldn't update favorite. \(error.localizedDescription)"
            }
        }
    }

    private func move(to album: MediaAlbum) {
        guard let index = currentIndex else { return }
        let item = list[index]
        let source = request.sourceAlbum
        let removesFromSource = source?.isEditable == true && source?.id != album.id
        Task {
            do {
                try await library.move([item], from: source, to: album)
                if removesFromSource { removeFromList(at: index) }
                toast = Toast(message: "\(removesFromSource ? "Moved" : "Added") to \(album.title)") {
                    if removesFromSource { reinsert(item, at: index) }
                    Task { try? await library.undoMove([item], from: source, to: album) }
                }
            } catch {
                errorMessage = "Couldn't move to \(album.title). \(error.localizedDescription)"
            }
        }
    }

    private func share() {
        guard let item = currentItem else { return }
        isSharing = true
        Task {
            do {
                let url = try await library.exportForSharing(item)
                shareItem = ShareItem(url: url)
            } catch {
                errorMessage = "Couldn't prepare this item for sharing. \(error.localizedDescription)"
            }
            isSharing = false
        }
    }

    private func loadFileName() {
        fileName = currentItem?.originalFileName() ?? ""
    }
}

private struct ActionLabel: View {
    let icon: String
    let title: String
    let tint: Color

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 21))
            Text(title).font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct ActionButton: View {
    let icon: String
    let title: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ActionLabel(icon: icon, title: title, tint: tint)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}
