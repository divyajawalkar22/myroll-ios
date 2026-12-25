import SwiftUI
import UIKit

// MARK: - Viewer presentation

/// What the full-screen viewer should show.
struct ViewerRequest: Identifiable {
    let id = UUID()
    let items: [MediaItem]
    let startID: String?
    /// The album the items came from. Moving an item removes it from this album (if editable).
    var sourceAlbum: MediaAlbum? = nil
    var title: String? = nil
}

extension View {
    /// Presents the full-screen viewer and passes the shared environment along.
    func mediaViewer(_ request: Binding<ViewerRequest?>) -> some View {
        modifier(MediaViewerPresenter(request: request))
    }
}

private struct MediaViewerPresenter: ViewModifier {
    @Binding var request: ViewerRequest?
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(AppRouter.self) private var router
    @Environment(ProStore.self) private var pro
    @Environment(LockedStore.self) private var locked

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $request) { request in
            ViewerScreen(request: request)
                .proScreens()
                .environment(library)
                .environment(pro)
                .environment(locked)
                .environment(metadata)
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(Palette.lime)
        }
        .onChange(of: router.closesViewer) {
            // Closing a viewer would also close what is open above it, such as an unsaved edit.
            if request != nil, UIApplication.shared.topViewController?.presentingViewController?.presentingViewController == nil { request = nil }
        }
    }
}

// MARK: - Date-grouped grid

/// One day of media in a grid. Android `MediaGrid` section.
struct DayGroup: Identifiable {
    let id: String
    let label: String
    let items: [MediaItem]

    /// "Today", "Yesterday", "Mon, 3 March" or "Mon, 3 March 2024" for other years.
    static func label(for date: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date else { return "Earlier" }
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        formatter.dateFormat = sameYear ? "EEE, d MMMM" : "EEE, d MMMM yyyy"
        return formatter.string(from: date)
    }

    /// Groups consecutive items (already sorted) by capture day.
    static func make(_ items: [MediaItem], calendar: Calendar = .current) -> [DayGroup] {
        var groups: [DayGroup] = []
        var currentKey: String?
        var bucket: [MediaItem] = []
        var bucketDate: Date?
        let now = Date()
        func flush() {
            guard let key = currentKey, !bucket.isEmpty else { return }
            groups.append(DayGroup(id: key, label: label(for: bucketDate, now: now, calendar: calendar), items: bucket))
        }
        for item in items {
            let key: String
            if let date = item.date {
                let c = calendar.dateComponents([.year, .month, .day], from: date)
                key = "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
            } else {
                key = "unknown"
            }
            if key != currentKey {
                flush()
                currentKey = key
                bucket = []
                bucketDate = item.date
            }
            bucket.append(item)
        }
        flush()
        return groups
    }
}

/// 3-column grid grouped by day. Long-press selects; while selecting, tap toggles.
struct MediaGrid: View {
    let items: [MediaItem]
    @Binding var selection: Set<String>
    var grouped = true
    let onOpen: (MediaItem) -> Void

    @Environment(PhotoLibrary.self) private var library
    @State private var groups: [DayGroup] = []
    @State private var signature = ""

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    private var currentSignature: String {
        "\(items.count)|\(items.first?.id ?? "")|\(items.last?.id ?? "")|\(grouped)"
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            if grouped {
                ForEach(groups) { group in
                    Section {
                        cells(group.items)
                    } header: {
                        HStack {
                            Text(group.label).scaledFont(14, weight: .semibold)
                            Spacer()
                            Text("\(group.items.count) item\(group.items.count == 1 ? "" : "s")")
                                .scaledFont(11)
                                .foregroundStyle(Palette.muted)
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 14)
                        .padding(.bottom, 6)
                    }
                }
            } else {
                cells(items)
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 24)
        .onAppear { regroup() }
        .onChange(of: currentSignature) { regroup() }
    }

    private func regroup() {
        let sig = currentSignature
        guard sig != signature || groups.isEmpty else { return }
        signature = sig
        groups = grouped ? DayGroup.make(items) : []
    }

    private func cells(_ list: [MediaItem]) -> some View {
        ForEach(list) { listed in
            let item = library.current(listed)
            MediaThumbnail(item: item, isSelecting: !selection.isEmpty, isSelected: selection.contains(item.id))
                .onTapGesture {
                    if selection.isEmpty {
                        onOpen(item)
                    } else {
                        toggle(item.id)
                    }
                }
                .onLongPressGesture(minimumDuration: 0.35) {
                    Haptics.press()
                    toggle(item.id)
                }
        }
    }

    private func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }
}

// MARK: - Selection action bar

struct SelectionAction: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    var isDestructive = false
    let perform: () -> Void
}

/// Android `MultiSelectActionBar`: sits above the tab bar, top corners rounded.
struct SelectionActionBar: View {
    let count: Int
    let total: Int
    let onClose: () -> Void
    let onSelectAll: () -> Void
    let actions: [SelectionAction]

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button(action: onClose) {
                    Image(systemName: "xmark").scaledFont(14, weight: .semibold).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Cancel selection")
                Text("\(count) selected")
                    .scaledFont(15, weight: .bold)
                    .foregroundStyle(Palette.lime)
                Spacer()
                Button(count == total ? "Deselect all" : "Select all", action: onSelectAll)
                    .scaledFont(12, weight: .semibold)
                    .foregroundStyle(Palette.lime)
            }
            HStack {
                ForEach(actions) { action in
                    Button(action: action.perform) {
                        VStack(spacing: 4) {
                            Image(systemName: action.icon).scaledFont(20)
                            Text(action.title).scaledFont(11)
                        }
                        .foregroundStyle(action.isDestructive ? Palette.danger : Palette.softWhite)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20)
                .fill(Palette.panelRaised)
                .shadow(color: .black.opacity(0.4), radius: 12, y: -2)
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - Library screen (grid with selection + actions)

/// Pushed grid screen used for albums, days, months, favorites, Recently added and Trash.
/// Android equivalent: `MediaLibraryScreen`.
struct MediaLibraryScreen: View {
    let title: String
    var subtitle: String? = nil
    let items: [MediaItem]
    var sourceAlbum: MediaAlbum? = nil
    var isTrash = false
    var grouped = true
    /// A big title that shrinks into the bar while scrolling, for albums.
    var largeTitle = false
    /// Overrides opening the full-screen viewer (the Sort grid switches to its own sorter instead).
    var onOpen: ((MediaItem) -> Void)? = nil
    /// Shown when there is nothing to list.
    var empty: EmptyState? = nil

    @Environment(PhotoLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @Environment(ProStore.self) private var pro
    @State private var viewer: ViewerRequest?
    @State private var selection: Set<String> = []
    /// The big title has scrolled away, so the bar shows a small one.
    @State private var titleIsAway = false
    @State private var showAlbumPicker = false
    /// Locked was chosen in the album picker, which still has to close.
    @State private var picksLocked = false
    @State private var lockRequest: LockRequest?
    @State private var confirmDelete = false
    @State private var shareItem: ShareItem?
    @State private var toast: Toast?
    @State private var errorMessage: String?

    /// Live list: drops items trashed (or restored, for the Trash screen) since this screen opened.
    private var visibleItems: [MediaItem] {
        items.filter { library.isTrashed($0.id) == isTrash }.map { library.current($0) }
    }

    private var selectedItems: [MediaItem] { visibleItems.filter { selection.contains($0.id) } }
    private var canModify: Bool { !(sourceAlbum?.isShared ?? false) }

    var body: some View {
        let list = visibleItems
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if largeTitle {
                    Text(title)
                        .scaledFont(34, weight: .black)
                        .kerning(-1)
                        .lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                        .background {
                            GeometryReader { geo in
                                let isAway = geo.frame(in: .scrollView).maxY < 12
                                Color.clear.onChange(of: isAway, initial: true) {
                                    withAnimation(.easeOut(duration: 0.18)) { titleIsAway = isAway }
                                }
                            }
                        }
                }
                if let subtitle {
                    Text(selection.isEmpty ? subtitle : "Tap items to select")
                        .scaledFont(largeTitle ? 14 : 12)
                        .foregroundStyle(selection.isEmpty ? Palette.muted : Palette.lime)
                }
                if isTrash {
                    Text("Items here are hidden in MyRoll only. Long-press to select, then restore them or delete them from your iPhone. Deleted items stay in Photos › Recently Deleted for 30 days.")
                        .scaledFont(12)
                        .foregroundStyle(Palette.muted)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            .hidesTabBarOnScroll(selection.isEmpty)

            if list.isEmpty, let empty {
                empty.padding(.top, 80)
            } else if list.isEmpty {
                EmptyState(
                    icon: isTrash ? "trash" : "photo",
                    title: isTrash ? "Trash is empty" : "Nothing here yet",
                    message: isTrash ? "Items you swipe left will appear here." : "Photos and videos you add will show up here."
                )
                .padding(.top, 80)
            } else {
                MediaGrid(items: list, selection: $selection, grouped: grouped) { item in
                    if let onOpen {
                        onOpen(item)
                    } else {
                        viewer = ViewerRequest(items: list, startID: item.id, sourceAlbum: sourceAlbum, title: title)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .background(Palette.ink)
        .navigationTitle(!selection.isEmpty ? "\(selection.count) selected" : largeTitle && !titleIsAway ? "" : title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !selection.isEmpty {
                SelectionActionBar(
                    count: selection.count,
                    total: list.count,
                    onClose: { withAnimation { selection = [] } },
                    onSelectAll: {
                        withAnimation { selection = selection.count == list.count ? [] : Set(list.map(\.id)) }
                    },
                    actions: actions
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: selection.isEmpty)
        .onChange(of: selection.isEmpty) { router.barScrolledAway = false }
        .overlay(alignment: .bottom) {
            if let toast {
                ToastView(toast: toast) { withAnimation { self.toast = nil } }
                    .padding(.bottom, selection.isEmpty ? 16 : 120)
            }
        }
        .task(id: toast?.id) {
            guard toast != nil else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { withAnimation { toast = nil } }
        }
        .mediaViewer($viewer)
        .sheet(isPresented: $showAlbumPicker, onDismiss: {
            guard picksLocked else { return }
            picksLocked = false
            lockRequest = LockRequest(items: selectedItems)
        }) {
            AlbumPickerSheet(excluding: sourceAlbum, onPickLocked: { picksLocked = true }) { album in moveSelection(to: album) }
        }
        .locksItems($lockRequest) { result in
            if !result.lockedIDs.isEmpty { withAnimation { selection = [] } }
            if !result.isProblem, let message = result.message { toast = Toast(message: message) }
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: item.contents).ignoresSafeArea()
        }
        .confirmationDialog(
            "Delete \(selection.count) item\(selection.count == 1 ? "" : "s") from your iPhone?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete permanently", role: .destructive) { deleteSelection() }
        } message: {
            Text("iOS will ask you to confirm. Items stay in Photos › Recently Deleted for 30 days.")
        }
        .errorAlert($errorMessage)
    }

    private var actions: [SelectionAction] {
        if isTrash {
            return [
                SelectionAction(title: "Restore", icon: "arrow.uturn.backward") { restoreSelection() },
                SelectionAction(title: "Delete permanently", icon: "trash", isDestructive: true) { confirmDelete = true },
            ]
        }
        var list = [SelectionAction(title: "Share", icon: "square.and.arrow.up") { shareSelection() }]
        if canModify {
            list.append(SelectionAction(title: "Move", icon: "folder") { pro.run(.albums) { showAlbumPicker = true } })
            list.append(SelectionAction(title: "Trash", icon: "trash", isDestructive: true) { trashSelection() })
        }
        return list
    }

    private func trashSelection() {
        let chosen = selectedItems
        library.moveToTrash(chosen)
        withAnimation { selection = [] }
        toast = Toast(message: "Moved \(chosen.count) item\(chosen.count == 1 ? "" : "s") to Trash") {
            library.restore(chosen)
        }
    }

    private func restoreSelection() {
        let chosen = selectedItems
        library.restore(chosen)
        withAnimation { selection = [] }
        toast = Toast(message: "Restored \(chosen.count) item\(chosen.count == 1 ? "" : "s")")
    }

    private func deleteSelection() {
        let chosen = selectedItems
        Task {
            do {
                try await library.deletePermanently(chosen)
                withAnimation { selection = [] }
            } catch {
                errorMessage = "Nothing was deleted. \(error.localizedDescription)"
            }
        }
    }

    private func moveSelection(to album: MediaAlbum) {
        let chosen = selectedItems
        Task {
            do {
                try await library.move(chosen, from: sourceAlbum, to: album)
                withAnimation { selection = [] }
                toast = Toast(message: "Moved \(chosen.count) item\(chosen.count == 1 ? "" : "s") to \(album.title)")
            } catch {
                errorMessage = "Couldn't move to \(album.title). \(error.localizedDescription)"
            }
        }
    }

    private func shareSelection() {
        let chosen = selectedItems
        Task {
            var contents: [Any] = []
            for item in chosen {
                if let content = try? await library.shareable(item) { contents.append(content) }
            }
            if contents.isEmpty {
                errorMessage = "Couldn't prepare these items for sharing."
            } else {
                shareItem = ShareItem(contents: contents)
            }
        }
    }
}

// MARK: - Small shared views

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .scaledFont(28)
                .foregroundStyle(Palette.lime)
                .padding(.bottom, 6)
            Text(title).scaledFont(17, weight: .medium)
            Text(message)
                .scaledFont(13)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .scaledFont(15, weight: .semibold)
                    .foregroundStyle(Palette.lime)
                    .frame(minHeight: 44)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity)
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    /// Files and Live Photos.
    let contents: [Any]
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Short message at the bottom of the screen, optionally with Undo (Android snackbar).
struct Toast: Identifiable {
    let id = UUID()
    let message: String
    var undo: (() -> Void)? = nil
}

struct ToastView: View {
    let toast: Toast
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(toast.message).scaledFont(14, weight: .medium).lineLimit(5)
            Spacer(minLength: 0)
            if let undo = toast.undo {
                Button("Undo") {
                    undo()
                    onDismiss()
                }
                .scaledFont(14, weight: .semibold)
                .foregroundStyle(Palette.lime)
            }
            Button(action: onDismiss) {
                Image(systemName: "xmark").scaledFont(12, weight: .semibold).foregroundStyle(Palette.lime)
            }
            .accessibilityLabel("Dismiss")
        }
        .foregroundStyle(Palette.softWhite)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 16)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Pill used in headers (Android SortHeader pills): radius 14, 12pt text.
struct HeaderPill: View {
    let title: String
    var icon: String? = nil
    var trailingIcon: String? = nil
    var highlighted = false

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).scaledFont(13, weight: .semibold) }
            Text(title).scaledFont(12, weight: highlighted ? .semibold : .medium)
            if let trailingIcon { Image(systemName: trailingIcon).scaledFont(10, weight: .semibold) }
        }
        .foregroundStyle(highlighted ? Palette.ink : Palette.softWhite)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(highlighted ? Palette.lime : Palette.panel, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Alert for naming a new album. Shared by the album picker and the Albums tab.
struct CreateAlbumAlert: ViewModifier {
    @Binding var isPresented: Bool
    let onCreated: (MediaAlbum) -> Void

    @Environment(PhotoLibrary.self) private var library
    @State private var name = ""
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .alert("Create album", isPresented: $isPresented) {
                TextField("Album name", text: $name)
                Button("Cancel", role: .cancel) { name = "" }
                Button("Create") { create() }
            } message: {
                Text("The album is added to your iPhone's Photos app.")
            }
            .alert(
                "Couldn't create album",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    private func create() {
        let text = name
        name = ""
        let trimmed: String
        switch AlbumName.check(text, existing: library.userAlbums.map(\.title)) {
        case .success(let checked): trimmed = checked
        case .failure(let problem):
            errorMessage = problem.errorDescription
            return
        }
        Task {
            do {
                if let album = try await library.createAlbum(named: trimmed) { onCreated(album) }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

extension View {
    func createAlbumAlert(isPresented: Binding<Bool>, onCreated: @escaping (MediaAlbum) -> Void) -> some View {
        modifier(CreateAlbumAlert(isPresented: isPresented, onCreated: onCreated))
    }

    func errorAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Something went wrong",
            isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

// MARK: - Album picker

/// "Move to album" sheet. Android `AlbumPickerSheet`: recent circles, then all albums as grid or list.
struct AlbumPickerSheet: View {
    var excluding: MediaAlbum? = nil
    /// Called just before the sheet closes. Wait for that before showing anything else. Nil hides Locked.
    var onPickLocked: (() -> Void)? = nil
    let onPick: (MediaAlbum) -> Void

    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @AppStorage("albumPickerGrid") private var showGrid = true
    @State private var showCreate = false

    private var albums: [MediaAlbum] { metadata.ordered(library.userAlbums).filter { $0.id != excluding?.id } }
    private var recent: [MediaAlbum] { library.recentAlbums.filter { $0.id != excluding?.id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Move to album").scaledFont(22, weight: .semibold)
                        Text("Choose where this item belongs").scaledFont(13).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    if library.canUseAlbums {
                        Button { showCreate = true } label: {
                            Label("New", systemImage: "plus").scaledFont(14, weight: .semibold)
                        }
                        .foregroundStyle(Palette.lime)
                    }
                }
                .padding(.top, 20)

                if library.canUseAlbums {
                    albumLists
                } else {
                    EmptyState.albumsNeedFullAccess.padding(.vertical, 20)
                    lockedChoice(asCard: false)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background(Palette.panel)
        .createAlbumAlert(isPresented: $showCreate) { album in pick(album) }
        .presentationDetents([.fraction(0.88), .large])
        .presentationBackground(Palette.panel)
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var albumLists: some View {
        SectionLabel(text: "Recent albums")
        if recent.isEmpty {
            Text("Your albums will show up here.").scaledFont(13).foregroundStyle(Palette.muted)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(recent) { album in
                        Button { pick(album) } label: {
                            VStack(spacing: 6) {
                                AlbumCover(album: album, cornerRadius: 32).frame(width: 64, height: 64)
                                Text(album.title).scaledFont(11).lineLimit(1)
                            }
                            .frame(width: 72)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("pick-\(album.title)")
                    }
                }
            }
        }

        HStack {
            SectionLabel(text: "All albums  \(albums.count)")
            Spacer()
            Button { showGrid.toggle() } label: {
                Image(systemName: showGrid ? "list.bullet" : "square.grid.2x2")
            }
            .foregroundStyle(Palette.muted)
            .accessibilityLabel(showGrid ? "Show as list" : "Show as grid")
        }
        if albums.isEmpty {
            EmptyState(
                icon: "rectangle.stack.badge.plus",
                title: "No albums yet",
                message: "Create one to start organizing.",
                actionTitle: "Create an album"
            ) { showCreate = true }
            .padding(.vertical, 20)
            lockedChoice(asCard: false)
        } else if showGrid {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(albums) { album in
                    Button { pick(album) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            AlbumCover(album: album, cornerRadius: 12, height: 92)
                            Text(album.title).scaledFont(12, weight: .medium).lineLimit(1)
                            Text("\(album.count) items").scaledFont(10).foregroundStyle(Palette.muted)
                        }
                        .padding(8)
                        .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 15))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pick-\(album.title)")
                }
                lockedChoice(asCard: true)
            }
        } else {
            VStack(spacing: 8) {
                ForEach(albums) { album in
                    Button { pick(album) } label: {
                        HStack(spacing: 12) {
                            AlbumCover(album: album, cornerRadius: 14).frame(width: 52, height: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.title).scaledFont(14)
                                Text("\(album.count) items").scaledFont(11).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            Image(systemName: "arrow.right").foregroundStyle(Palette.muted)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pick-\(album.title)")
                }
                lockedChoice(asCard: false)
            }
        }
    }

    @ViewBuilder
    private func lockedChoice(asCard: Bool) -> some View {
        if let onPickLocked {
            Button {
                // Without Pro, the Pro screen shows once this sheet is gone.
                pro.run(.locked, onPickLocked)
                dismiss()
            } label: { LockedChoice(asCard: asCard) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pick-locked")
        }
    }

    private func pick(_ album: MediaAlbum) {
        onPick(album)
        dismiss()
    }
}
