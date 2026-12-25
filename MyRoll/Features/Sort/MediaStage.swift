import SwiftUI

/// The one-at-a-time sorter. Android equivalent: `MediaStage`.
/// - Swipe up / down: next / previous. The next photo is already there and follows the finger.
/// - Swipe left past a quarter of the width: Trash.
/// - Swipe right: undo, up to 10 times.
/// - Pull down on the first item: refresh.
/// - Right rail (Reels-style): Favorite, Tag, Move (tap = album sheet, hold + slide = quick move), Share.
/// - Pinch or double-tap to zoom. Hold a video for 2× or a Live Photo to play it.
struct MediaStage<Header: View>: View {
    let items: [MediaItem]
    @Binding var currentID: String?
    var sourceAlbum: MediaAlbum? = nil
    /// Called after an item leaves the list (moved out of the source album).
    var onItemRemoved: (MediaItem) -> Void = { _ in }
    /// Called with the id of an item that moved into Locked.
    var onItemLocked: (String) -> Void = { _ in }
    /// Called when undo brings an item back, so the list can show it.
    let onItemReturned: (MediaItem) -> Void
    let session: SortSession
    /// False while another tab is open: videos stop.
    var isOnScreen = true
    @Binding var isImmersive: Bool
    /// Pulling down on the first item. Nil turns it off.
    var onRefresh: (() -> Void)? = nil
    /// Shown when there is nothing to sort.
    var empty = EmptyState(icon: "photo", title: "Nothing left here", message: "Every item in this list was moved or trashed.")
    @ViewBuilder var header: () -> Header

    @Environment(PhotoLibrary.self) private var library
    @Environment(ProStore.self) private var pro
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var drag: CGSize = .zero
    @State private var dragStartX: CGFloat = 0
    /// What letting go now would do. A haptic tick marks the moment it changes.
    @State private var armed = ViewerSwipe.Outcome.none
    /// The photo or video uses this touch itself, so the page stays put until the finger lifts.
    @State private var dragIgnored = false
    @GestureState private var isDragging = false
    @State private var zoomed = false
    @State private var pinching = false
    @State private var favoriteOverrides: [String: Bool] = [:]
    @State private var heartCount = 0
    @State private var toast: Toast?
    @State private var errorMessage: String?
    @State private var showAlbumPicker = false
    /// Locked was chosen in the album picker, which still has to close.
    @State private var picksLocked = false
    @State private var lockRequest: LockRequest?
    /// Shown after locking. Remembered before, because the item is off the list by then.
    @State private var idAfterLocking: String?
    @State private var tagItem: MediaItem?
    @State private var detailsItem: MediaItem?
    @State private var editItem: MediaItem?
    @State private var shareItem: ShareItem?
    @State private var isPreparingShare = false
    @State private var palette = MovePaletteState()
    @State private var video = VideoPlayback()
    /// A held finger belongs to the photo or video, not to the sorter.
    @State private var holding = false
    @AppStorage("videoSoundOn") private var videoSoundOn = true

    private var index: Int? {
        guard let currentID else { return items.isEmpty ? nil : 0 }
        return items.firstIndex { $0.id == currentID } ?? (items.isEmpty ? nil : 0)
    }

    private var current: MediaItem? { index.map { library.current(items[$0]) } }
    private var isReadOnly: Bool { sourceAlbum?.isShared ?? false }

    private func isFavorite(_ item: MediaItem) -> Bool { favoriteOverrides[item.id] ?? item.isFavorite }

    private var hasSheet: Bool { showAlbumPicker || tagItem != nil || detailsItem != nil || editItem != nil || shareItem != nil }

    private var limits: ViewerSwipe.Limits {
        ViewerSwipe.Limits(
            hasNext: index.map { $0 < items.count - 1 } ?? false,
            hasPrevious: index.map { $0 > 0 } ?? false,
            canTrash: !isReadOnly && !session.isChanging,
            canUndo: session.canUndo,
            canRefresh: onRefresh != nil
        )
    }

    var body: some View {
        observed
            .foregroundStyle(Palette.softWhite)
            .statusBarHidden(isImmersive)
            .sheet(isPresented: $showAlbumPicker, onDismiss: {
                guard picksLocked else { return }
                picksLocked = false
                guard let item = current else { return }
                idAfterLocking = index.flatMap { nextID(afterRemoving: $0) }
                lockRequest = LockRequest(items: [item])
            }) {
                AlbumPickerSheet(excluding: sourceAlbum, onPickLocked: { picksLocked = true }) { album in move(to: album) }
            }
            .locksItems($lockRequest) { finishLocking($0) }
            .sheet(item: $tagItem) { TagEditorSheet(item: $0) }
            .sheet(item: $detailsItem) { MediaDetailsSheet(item: $0) }
            .fullScreenCover(item: $editItem) { item in
                MediaEditor(item: item, album: sourceAlbum) { session.show($0) }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: item.contents).ignoresSafeArea()
            }
            .errorAlert($errorMessage)
    }

    private var stage: some View {
        GeometryReader { geo in
            ZStack {
                Palette.stage.ignoresSafeArea()

                if current != nil {
                    GeometryReader { screen in pager(size: screen.size) }
                        .ignoresSafeArea()
                } else {
                    empty
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .simultaneousGesture(stageDrag(size: geo.size))
                }

                if onRefresh != nil, index == 0, drag.height > 0, drag.height > abs(drag.width) {
                    RefreshMark(progress: min(1, drag.height / ViewerSwipe.pullDistance))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 18)
                }

                if !isImmersive {
                    chrome(size: geo.size)
                }

                if let item = current, item.isVideo, video.isActive {
                    VideoOverlay(video: video, videoSize: item.pixelSize, bottom: isImmersive ? 10 : MyRollTabBar.height) {
                        if !isImmersive { caption(item) }
                    }
                    .simultaneousGesture(stageDrag(size: geo.size))
                }

                if isImmersive {
                    Button {
                        withAnimation { isImmersive = false }
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .scaledFont(18, weight: .semibold)
                            .frame(width: 48, height: 48)
                            .background(Color.black.opacity(0.6), in: Circle())
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(12)
                    .accessibilityLabel("Exit full screen")
                }

                HeartBurst(count: heartCount).id(currentID)
                ActionStamp(stamp: session.stamp)

                if let toast {
                    VStack {
                        Spacer()
                        ToastView(toast: toast) { withAnimation { self.toast = nil } }
                            .padding(.bottom, MyRollTabBar.height + 22)
                    }
                }
            }
            .coordinateSpace(name: "stage")
        }
    }

    /// The stage, and what it does when something around it changes.
    private var observed: some View {
        stage
        .onChange(of: isDragging) {
            // Also runs when iOS cancels a swipe, for example for a phone call.
            guard !isDragging else { return }
            dragIgnored = false
            settle()
        }
        .onChange(of: zoomed) { if zoomed { settle() } }
        .onChange(of: isOnScreen) { if !isOnScreen { video.stop() } }
        .onChange(of: scenePhase) { video.setAppActive(scenePhase == .active) }
        .onChange(of: hasSheet) { if hasSheet { video.pause() } }
        .onDisappear { video.stop() }
        .task(id: toast?.id) {
            guard toast != nil else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { withAnimation { toast = nil } }
        }
        .task(id: "\(current?.id ?? "")|\(library.revision)") {
            guard let index else { return }
            // The neighbors too, so their names are ready after a swipe.
            await library.loadNames(for: [index, index + 1, index - 1].filter { items.indices.contains($0) }.map { items[$0] })
        }
        .onChange(of: currentID) {
            zoomed = false
            pinching = false
            holding = false
            video.stop()
        }
    }

    // MARK: Pages

    private struct Page: Identifiable {
        let item: MediaItem
        /// -1 above the screen, 0 on it, 1 below it.
        let place: Int
        var id: String { item.id }
    }

    /// The item on screen and its neighbors, which load ahead so a swipe never shows an empty page.
    private var pages: [Page] {
        guard let index else { return [] }
        return (-1...1).compactMap { place in
            items.indices.contains(index + place) ? Page(item: library.current(items[index + place]), place: place) : nil
        }
    }

    private func pager(size: CGSize) -> some View {
        let pose = ViewerSwipe.pose(of: drag, startX: dragStartX, size: size, limits: limits)
        let isVertical = abs(drag.height) > abs(drag.width)
        return ZStack {
            ForEach(pages) { page in
                let isCurrent = page.place == 0
                pageContent(page.item, isCurrent: isCurrent)
                    .frame(width: size.width, height: size.height)
                    .rotationEffect(.degrees(isCurrent ? pose.degrees : 0))
                    .offset(x: isCurrent ? pose.x : 0,
                            y: CGFloat(page.place) * size.height + (isCurrent || isVertical ? pose.y : 0))
                    .zIndex(isCurrent ? 1 : 0)
                    .accessibilityHidden(!isCurrent)
                    // Trashed items leave to the left. Everything else comes and goes outside the screen.
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .simultaneousGesture(stageDrag(size: size), including: zoomed ? .subviews : .all)
    }

    @ViewBuilder
    private func pageContent(_ item: MediaItem, isCurrent: Bool) -> some View {
        if item.isVideo {
            VideoPage(item: item, isCurrent: isCurrent, video: video, soundOn: $videoSoundOn,
                      isZoomed: $zoomed, isPinching: $pinching, isHolding: $holding, accessibility: accessibility(for: item))
        } else {
            PhotoPage(item: item, isCurrent: isCurrent, isZoomed: $zoomed, isPinching: $pinching, isHolding: $holding,
                      accessibility: accessibility(for: item))
        }
    }

    private func accessibility(for item: MediaItem) -> StageAccessibility {
        StageAccessibility(
            label: item.isVideo ? "Video" : "Photo",
            value: "\((index ?? 0) + 1) of \(items.count)",
            step: { step($0) },
            trash: isReadOnly ? nil : { trashCurrent() },
            undo: session.canUndo ? { undo() } : nil
        )
    }

    private func stageDrag(size: CGSize) -> some Gesture {
        // Measured on the whole screen, because swipes can also start on the caption.
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                if pinching || zoomed || holding || video.isScrubbing { dragIgnored = true }
                guard !dragIgnored else {
                    settle()
                    return
                }
                dragStartX = value.startLocation.x
                drag = value.translation
                let outcome = ViewerSwipe.outcome(of: drag, startX: dragStartX, width: size.width, limits: limits)
                if outcome != armed {
                    armed = outcome
                    if outcome == .trash || outcome == .undo || outcome == .refresh { Haptics.press() }
                }
            }
            .onEnded { value in
                guard !dragIgnored else { return }
                switch ViewerSwipe.outcome(of: value.translation, startX: value.startLocation.x, width: size.width, limits: limits) {
                case .next: step(1)
                case .previous: step(-1)
                case .trash: trashCurrent()
                case .refresh:
                    settle()
                    onRefresh?()
                case .undo: undo()
                case .none: settle()
                }
            }
    }

    /// Puts the photo back in the middle.
    private func settle() {
        armed = .none
        guard drag != .zero else { return }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) { drag = .zero }
    }

    /// Shows the next (1) or previous (-1) item.
    private func step(_ delta: Int) {
        guard let index, items.indices.contains(index + delta) else { return settle() }
        if delta > 0 { session.countSeen() }
        show(items[index + delta].id)
    }

    private func show(_ id: String?) {
        armed = .none
        withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.2)) {
            drag = .zero
            currentID = id
        }
    }

    // MARK: Chrome

    private func chrome(size: CGSize) -> some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [Color.black.opacity(0.67), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 180)
                Spacer()
                if !video.isActive {
                    LinearGradient(colors: [.clear, Color.black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 260)
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                header()
                    .opacity(video.hidesControls ? 0 : 1)
                if current?.isLivePhoto == true {
                    LivePhotoBadge(isActive: holding)
                        .opacity(1 - min(1, max(abs(drag.width), abs(drag.height)) / 160))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 14)
                        .padding(.top, 8)
                }
                Spacer()
                // A started video shows its caption above its line instead.
                if let item = current, !video.isActive {
                    caption(item)
                        .simultaneousGesture(stageDrag(size: size))
                        .padding(.bottom, MyRollTabBar.height)
                }
            }

            Group {
                if let item = current { actionRail(item) } else if session.canUndo { undoButton }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 10)
            .padding(.bottom, MyRollTabBar.height + 88)
            .opacity(video.hidesControls ? 0 : 1)
        }
        .animation(.easeOut(duration: 0.16), value: video.hidesControls)
    }

    private func caption(_ item: MediaItem) -> some View {
        MediaCaption(item: item, onOpen: { detailsItem = item }, onEdit: { pro.run(.editor) { editItem = item } })
            .padding(.leading, 12)
            .padding(.trailing, 92)
            .padding(.bottom, 8)
    }

    private func actionRail(_ item: MediaItem) -> some View {
        let favorite = isFavorite(item)
        return VStack(spacing: 9) {
            if !isReadOnly {
                RailButton(icon: favorite ? "heart.fill" : "heart", title: "Favorite",
                           tint: favorite ? Palette.heart : Palette.softWhite) { toggleFavorite(item) }
            }
            RailButton(icon: "tag", title: "Tag") { pro.run(.tags) { tagItem = item } }
            if !isReadOnly {
                moveButton
            }
            RailButton(icon: "square.and.arrow.up", title: isPreparingShare ? "Wait…" : "Share") { share(item) }
                .disabled(isPreparingShare)
            undoButton
        }
    }

    private var undoButton: some View {
        RailButton(icon: "arrow.uturn.backward", title: "Undo", action: undo)
            .disabled(!session.canUndo)
            .opacity(session.canUndo ? 1 : 0.45)
            .accessibilityIdentifier("sort-undo")
    }

    // MARK: Move (tap = sheet, hold + slide = quick move)

    private var moveButton: some View {
        VStack(spacing: 4) {
            Image(systemName: "paperplane.fill")
                .scaledFont(21)
                .foregroundStyle(Palette.lime)
                .frame(width: 50, height: 50)
                .background(Palette.moveButton, in: Circle())
            Text("Move").scaledFont(10, weight: .medium)
                .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 4)
        .contentShape(Rectangle())
        .overlay(alignment: .trailing) {
            if palette.isShown {
                MovePalette(
                    albums: library.recentAlbums.filter { $0.id != sourceAlbum?.id },
                    hovered: palette.hovered,
                    onFrame: { id, frame in palette.frames[id] = frame },
                    onClose: { withAnimation { palette = MovePaletteState() } }
                )
                .fixedSize()
                .offset(x: -62, y: -8)
                .transition(.scale(scale: 0.8, anchor: .trailing).combined(with: .opacity))
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("stage"))
                .onChanged { value in
                    if palette.pressStart == nil {
                        palette.pressStart = Date()
                        let start = palette.pressStart
                        Task {
                            try? await Task.sleep(nanoseconds: 450_000_000)
                            if palette.pressStart == start, !palette.isShown {
                                Haptics.press()
                                withAnimation(.spring(response: 0.25)) { palette.isShown = true }
                            }
                        }
                    }
                    if palette.isShown {
                        let hit = palette.frames.first { $0.value.insetBy(dx: -6, dy: -6).contains(value.location) }?.key
                        if hit != palette.hovered {
                            palette.hovered = hit
                            if hit != nil { Haptics.tick() }
                        }
                    }
                }
                .onEnded { value in
                    let wasShown = palette.isShown
                    let target = palette.hovered
                    let moved = hypot(value.translation.width, value.translation.height)
                    withAnimation { palette = MovePaletteState() }
                    if wasShown {
                        if target == "all" {
                            pro.run(.albums) { showAlbumPicker = true }
                        } else if let target, let album = library.album(withID: target) {
                            pro.run(.albums) { move(to: album) }
                        }
                    } else if moved < 10 {
                        pro.run(.albums) { showAlbumPicker = true }
                    }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Move")
        .accessibilityHint("Opens the album list. Press and hold for recent albums.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { pro.run(.albums) { showAlbumPicker = true } }
    }

    // MARK: Actions

    private func toggleFavorite(_ item: MediaItem) {
        let newValue = !isFavorite(item)
        favoriteOverrides[item.id] = newValue
        Haptics.tick()
        if newValue && !reduceMotion { heartCount += 1 }
        Task {
            do {
                try await library.setFavorite(item, newValue)
            } catch {
                favoriteOverrides[item.id] = !newValue
                errorMessage = "Couldn't update favorite. \(error.localizedDescription)"
            }
        }
    }

    private func nextID(afterRemoving index: Int) -> String? {
        if items.indices.contains(index + 1) { return items[index + 1].id }
        if index > 0 { return items[index - 1].id }
        return nil
    }

    private func trashCurrent() {
        guard let index, let item = current, !session.isChanging else { return }
        let next = nextID(afterRemoving: index)
        armed = .none
        withAnimation(.easeOut(duration: 0.25)) {
            drag = .zero
            session.trash(item, in: library)
            currentID = next
        }
    }

    /// The next item shows at once, while iOS saves the change.
    private func move(to album: MediaAlbum) {
        guard let index, let item = current, !session.isChanging else { return }
        let source = sourceAlbum
        let leavesList = source?.isEditable == true && source?.id != album.id
        if leavesList || index < items.count - 1 { show(nextID(afterRemoving: index)) }
        Task {
            do {
                try await session.move(item, from: source, to: album, in: library)
                if leavesList { onItemRemoved(item) }
            } catch {
                show(item.id)
                errorMessage = "Move canceled. The item wasn't changed. \(error.localizedDescription)"
            }
        }
    }

    private func finishLocking(_ result: LockResult) {
        if let id = result.lockedIDs.first {
            show(idAfterLocking)
            onItemLocked(id)
            session.show("Locked")
        }
        if !result.isProblem, let message = result.message { withAnimation { toast = Toast(message: message) } }
    }

    private func undo() {
        settle()
        guard session.canUndo else { return }
        Task {
            do {
                try await session.undo(in: library) { item in
                    withAnimation(.easeOut(duration: 0.25)) { onItemReturned(item) }
                }
            } catch {
                errorMessage = "Couldn't undo the move. \(error.localizedDescription)"
            }
        }
    }

    private func share(_ item: MediaItem) {
        isPreparingShare = true
        Task {
            do {
                shareItem = ShareItem(contents: [try await library.shareable(item)])
            } catch {
                errorMessage = "Couldn't prepare this item for sharing. \(error.localizedDescription)"
            }
            isPreparingShare = false
        }
    }
}
