import AVFoundation
import Photos
import SwiftUI
import UIKit

/// The one-at-a-time sorter. Android equivalent: `MediaStage`.
/// - Swipe up / down: next / previous (media follows the finger, rubber-bands at the ends).
/// - Swipe left past 36%: "Release to trash".
/// - Right rail (Reels-style): Favorite, Tag, Move (tap = album sheet, hold + slide = quick move), Share.
/// - Pinch / double-tap to zoom photos.
struct MediaStage<Header: View>: View {
    let items: [MediaItem]
    @Binding var currentID: String?
    var sourceAlbum: MediaAlbum? = nil
    /// Called after an item leaves the list (moved out of the source album).
    var onItemRemoved: (MediaItem) -> Void = { _ in }
    @Binding var isImmersive: Bool
    @ViewBuilder var header: () -> Header

    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata

    @State private var dragOffset: CGSize = .zero
    @State private var dragAxis: Axis?
    @State private var passedTrashThreshold = false
    @State private var direction = 1
    @State private var zoomed = false
    @State private var favoriteOverrides: [String: Bool] = [:]
    @State private var isBusy = false
    @State private var toast: Toast?
    @State private var errorMessage: String?
    @State private var showAlbumPicker = false
    @State private var tagItem: MediaItem?
    @State private var shareItem: ShareItem?
    @State private var isPreparingShare = false
    @State private var palette = MovePaletteState()
    @State private var videoPlaying = false

    private var index: Int? {
        guard let currentID else { return items.isEmpty ? nil : 0 }
        return items.firstIndex { $0.id == currentID } ?? (items.isEmpty ? nil : 0)
    }

    private var current: MediaItem? { index.map { library.current(items[$0]) } }
    private var isReadOnly: Bool { sourceAlbum?.isShared ?? false }

    private func isFavorite(_ item: MediaItem) -> Bool { favoriteOverrides[item.id] ?? item.isFavorite }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Palette.stage.ignoresSafeArea()

                if let item = current {
                    mediaLayer(item, size: geo.size)
                } else {
                    EmptyState(icon: "photo", title: "No media to show",
                               message: "Try another filter, or update which photos and videos MyRoll can see.")
                }

                if !isImmersive {
                    chrome(size: geo.size)
                }

                if dragAxis == .horizontal, dragOffset.width < 0 {
                    ReleaseToTrashPill(progress: min(1, -dragOffset.width / (geo.size.width * 0.36)))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 18)
                        .opacity(-dragOffset.width / geo.size.width > 0.08 ? 1 : 0)
                }

                if isImmersive {
                    Button {
                        withAnimation { isImmersive = false }
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 48, height: 48)
                            .background(Color.black.opacity(0.6), in: Circle())
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(12)
                    .accessibilityLabel("Exit full screen")
                }

                if isBusy {
                    Color.black.opacity(0.4).ignoresSafeArea()
                    ProgressView().tint(Palette.lime)
                }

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
        .foregroundStyle(Palette.softWhite)
        .statusBarHidden(isImmersive)
        .task(id: toast?.id) {
            guard toast != nil else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { withAnimation { toast = nil } }
        }
        .onChange(of: currentID) {
            zoomed = false
            videoPlaying = false
        }
        .sheet(isPresented: $showAlbumPicker) {
            AlbumPickerSheet(excluding: sourceAlbum) { album in move(to: album) }
        }
        .sheet(item: $tagItem) { item in
            TagEditorSheet(item: item) { message in toast = Toast(message: message) }
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: item.urls).ignoresSafeArea()
        }
        .errorAlert($errorMessage)
    }

    // MARK: Media layer

    private func mediaLayer(_ item: MediaItem, size: CGSize) -> some View {
        Group {
            if item.isVideo {
                StageVideoView(asset: item.asset, isPlaying: $videoPlaying, showsInfo: !isImmersive,
                               title: fileTitle(item), subtitle: detailLine(item))
            } else {
                ZoomableAssetImage(asset: item.asset, isZoomed: $zoomed)
            }
        }
        .id(item.id)
        .transition(.asymmetric(
            insertion: .move(edge: direction > 0 ? .bottom : .top).combined(with: .opacity),
            removal: .move(edge: direction > 0 ? .top : .bottom).combined(with: .opacity)
        ))
        .frame(width: size.width, height: size.height)
        .offset(x: dragAxis == .horizontal ? dragOffset.width : 0,
                y: dragAxis == .vertical ? dragOffset.height : 0)
        .contentShape(Rectangle())
        .gesture(stageDrag(size: size), including: zoomed ? .subviews : .all)
    }

    private func stageDrag(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let dx = value.translation.width, dy = value.translation.height
                if dragAxis == nil {
                    if abs(dy) > abs(dx) * 1.25 { dragAxis = .vertical } else if abs(dx) > abs(dy) * 1.25 { dragAxis = .horizontal }
                }
                switch dragAxis {
                case .vertical:
                    let atEnd = (dy < 0 && index == items.count - 1) || (dy > 0 && index == 0)
                    let factor: CGFloat = atEnd ? 0.28 : 0.72
                    let limit = size.height * (atEnd ? 0.07 : 0.24)
                    dragOffset = CGSize(width: 0, height: max(-limit, min(limit, dy * factor)))
                case .horizontal:
                    guard !isReadOnly else { return }
                    let x = max(-size.width * 0.42, min(size.width * 0.12, dx))
                    dragOffset = CGSize(width: x, height: 0)
                    let passed = x <= -size.width * 0.36
                    if passed != passedTrashThreshold {
                        passedTrashThreshold = passed
                        if passed { Haptics.press() }
                    }
                default:
                    break
                }
            }
            .onEnded { value in
                let dx = value.translation.width, dy = value.translation.height
                let axis = dragAxis
                dragAxis = nil
                passedTrashThreshold = false
                if axis == .vertical, abs(dy) > 26 {
                    dragOffset = .zero
                    step(dy < 0 ? 1 : -1)
                } else if axis == .horizontal, !isReadOnly, dx <= -size.width * 0.36 {
                    dragOffset = .zero
                    trashCurrent()
                } else {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) { dragOffset = .zero }
                }
            }
    }

    private func step(_ delta: Int) {
        guard let index else { return }
        let target = index + delta
        guard items.indices.contains(target) else {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) { dragOffset = .zero }
            return
        }
        direction = delta
        withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.295)) {
            currentID = items[target].id
        }
    }

    // MARK: Chrome

    private func chrome(size: CGSize) -> some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [Color.black.opacity(0.67), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 180)
                Spacer()
                if current?.isVideo == false {
                    LinearGradient(colors: [.clear, Color.black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 260)
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                header()
                Spacer()
                if let item = current, !item.isVideo {
                    detailsCard(item)
                        .padding(.leading, 12)
                        .padding(.trailing, 92)
                        .padding(.bottom, MyRollTabBar.height + 8)
                }
            }

            if let item = current {
                actionRail(item)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 10)
                    .padding(.bottom, MyRollTabBar.height + 88)
            }
        }
    }

    private func fileTitle(_ item: MediaItem) -> String {
        let name = library.fileNames[item.id] ?? item.originalFileName()
        return name.isEmpty ? "Untitled media" : name
    }

    private func detailLine(_ item: MediaItem) -> String {
        let place = library.albumName(for: item).map { "In \($0)" } ?? "Gallery"
        return "\(Formatting.date(item.date))  ·  \(place)"
    }

    private func detailsCard(_ item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(fileTitle(item)).font(.system(size: 14, weight: .medium)).lineLimit(1)
            Text(detailLine(item)).font(.system(size: 11)).foregroundStyle(Palette.muted).lineLimit(1)
            let tags = metadata.tags(for: item.id)
            if !tags.isEmpty {
                Text(tags.map { "#\($0)" }.joined(separator: "  "))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.lime)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x10130F, opacity: 0.6), in: RoundedRectangle(cornerRadius: 14))
    }

    private func actionRail(_ item: MediaItem) -> some View {
        let favorite = isFavorite(item)
        return VStack(spacing: 9) {
            if !isReadOnly {
                RailButton(icon: favorite ? "heart.fill" : "heart", title: "Favorite",
                           tint: favorite ? Palette.heart : Palette.softWhite) { toggleFavorite(item) }
            }
            RailButton(icon: "tag", title: "Tag") { tagItem = item }
            if !isReadOnly {
                moveButton
            }
            RailButton(icon: "square.and.arrow.up", title: isPreparingShare ? "Wait…" : "Share") { share(item) }
                .disabled(isPreparingShare)
        }
    }

    // MARK: Move (tap = sheet, hold + slide = quick move)

    private var moveButton: some View {
        VStack(spacing: 4) {
            Image(systemName: "paperplane.fill")
                .font(.system(size: 21))
                .foregroundStyle(Palette.lime)
                .frame(width: 50, height: 50)
                .background(Palette.moveButton, in: Circle())
            Text("Move").font(.system(size: 10, weight: .medium))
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
                            showAlbumPicker = true
                        } else if let target, let album = library.album(withID: target) {
                            move(to: album)
                        }
                    } else if moved < 10 {
                        showAlbumPicker = true
                    }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Move")
        .accessibilityHint("Opens the album list. Press and hold for recent albums.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { showAlbumPicker = true }
    }

    // MARK: Actions

    private func toggleFavorite(_ item: MediaItem) {
        let newValue = !isFavorite(item)
        favoriteOverrides[item.id] = newValue
        Haptics.tick()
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
        guard let index, let item = current else { return }
        let next = nextID(afterRemoving: index)
        direction = 1
        withAnimation(.easeOut(duration: 0.25)) {
            library.moveToTrash([item])
            currentID = next
        }
        toast = Toast(message: "Moved to Trash") {
            library.restore([item])
            currentID = item.id
        }
    }

    private func move(to album: MediaAlbum) {
        guard let index, let item = current else { return }
        let source = sourceAlbum
        let leavesList = source?.isEditable == true && source?.id != album.id
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let record = try await library.move([item], from: source, to: album)
                if leavesList {
                    let next = nextID(afterRemoving: index)
                    direction = 1
                    withAnimation { currentID = next }
                    onItemRemoved(item)
                }
                toast = Toast(message: "Moved to \(album.title)") {
                    Task {
                        do {
                            try await library.undoMove(record)
                            toast = Toast(message: "Move undone")
                        } catch {
                            errorMessage = "Couldn't undo the move. \(error.localizedDescription)"
                        }
                    }
                }
            } catch {
                errorMessage = "Move canceled. The item wasn't changed. \(error.localizedDescription)"
            }
        }
    }

    private func share(_ item: MediaItem) {
        isPreparingShare = true
        Task {
            do {
                shareItem = ShareItem(urls: [try await library.exportForSharing(item)])
            } catch {
                errorMessage = "Couldn't prepare this item for sharing. \(error.localizedDescription)"
            }
            isPreparingShare = false
        }
    }
}

// MARK: - Rail pieces

/// 48pt circle with a label below (Android rail button).
struct RailButton: View {
    let icon: String
    let title: String
    var tint: Color = Palette.softWhite
    var size: CGFloat = 48
    var background: Color = Color.black.opacity(0.35)
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 21))
                    .foregroundStyle(tint)
                    .frame(width: size, height: size)
                    .background(background, in: Circle())
                Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.softWhite)
            }
            .shadow(color: .black.opacity(0.35), radius: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Red "RELEASE TO TRASH" pill (Android: #FF476F at 88%, grows with progress).
struct ReleaseToTrashPill: View {
    let progress: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
            Text("RELEASE TO TRASH").font(.system(size: 10, weight: .bold)).kerning(0.5)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Palette.trashRed.opacity(0.88), in: RoundedRectangle(cornerRadius: 12))
        .opacity(0.45 + 0.55 * progress)
        .scaleEffect(0.92 + 0.08 * progress)
    }
}

struct MovePaletteState {
    var isShown = false
    var pressStart: Date?
    var hovered: String?
    var frames: [String: CGRect] = [:]
}

/// Recent-album circles + "All" shown while holding Move.
struct MovePalette: View {
    let albums: [MediaAlbum]
    let hovered: String?
    /// Reports each target's frame in the "stage" coordinate space, for hit-testing while sliding.
    let onFrame: (String, CGRect) -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 1) {
            ForEach(albums.prefix(3)) { album in
                target(id: album.id, title: album.title) {
                    AlbumCover(album: album, cornerRadius: 25).frame(width: 50, height: 50)
                }
            }
            target(id: "all", title: "All") {
                Image(systemName: "folder")
                    .font(.system(size: 20))
                    .foregroundStyle(Palette.lime)
                    .frame(width: 50, height: 50)
                    .background(Palette.panelRaised, in: Circle())
            }
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 30)
            }
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .background(Color(hex: 0x1A1D18, opacity: 0.95), in: Capsule())
        .shadow(color: .black.opacity(0.5), radius: 12)
    }

    private func target<Content: View>(id: String, title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 3) {
            content()
                .overlay(Circle().strokeBorder(Palette.lime, lineWidth: hovered == id ? 2 : 0))
                .scaleEffect(hovered == id ? 1.08 : 1)
            Text(title).font(.system(size: 9)).lineLimit(1)
        }
        .frame(width: 56)
        .background(
            GeometryReader { geo in
                let frame = geo.frame(in: .named("stage"))
                Color.clear
                    .onAppear { onFrame(id, frame) }
                    .onChange(of: frame) { onFrame(id, frame) }
            }
        )
        .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

// MARK: - Zoomable photo

/// Pinch 1–4x, pan when zoomed, double-tap toggles 1x / 2x (Android behaviour).
struct ZoomableAssetImage: View {
    let asset: PHAsset
    @Binding var isZoomed: Bool

    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            AssetImage(asset: asset, contentMode: .fit, pointSize: nil)
                .frame(width: geo.size.width, height: geo.size.height)
                .scaleEffect(scale)
                .offset(offset)
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            scale = min(4, max(1, baseScale * value.magnification))
                            isZoomed = scale > 1.01
                        }
                        .onEnded { _ in
                            baseScale = scale
                            if scale <= 1.01 { reset() } else { clampOffset(geo.size) }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { value in
                            guard scale > 1.01 else { return }
                            offset = CGSize(width: baseOffset.width + value.translation.width,
                                            height: baseOffset.height + value.translation.height)
                        }
                        .onEnded { _ in
                            guard scale > 1.01 else { return }
                            clampOffset(geo.size)
                        },
                    including: scale > 1.01 ? .all : .none
                )
                .onTapGesture(count: 2) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        if scale > 1.01 { reset() } else { scale = 2; baseScale = 2; isZoomed = true }
                    }
                }
        }
        .clipped()
    }

    private func clampOffset(_ size: CGSize) {
        let maxX = size.width * (scale - 1) / 2
        let maxY = size.height * (scale - 1) / 2
        withAnimation(.easeOut(duration: 0.15)) {
            offset = CGSize(width: max(-maxX, min(maxX, offset.width)), height: max(-maxY, min(maxY, offset.height)))
        }
        baseOffset = offset
    }

    private func reset() {
        scale = 1
        baseScale = 1
        offset = .zero
        baseOffset = .zero
        isZoomed = false
    }
}

// MARK: - Video

/// Video page: poster + big play button; while playing, tap toggles pause and a control row shows
/// play/pause, time, scrubber and speed (Android video overlay). Uses AVPlayerLayer so swipes still work.
struct StageVideoView: View {
    let asset: PHAsset
    @Binding var isPlaying: Bool
    var showsInfo: Bool
    var title: String
    var subtitle: String

    @Environment(PhotoLibrary.self) private var library
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var current: Double = 0
    @State private var duration: Double = 0
    @State private var speed: Float = 1
    @State private var timeObserver: Any?
    @State private var feedbackIcon: String?

    var body: some View {
        ZStack {
            AssetImage(asset: asset, contentMode: .fit, pointSize: nil)
                .opacity(player == nil ? 1 : 0)
            if let player {
                PlayerLayerView(player: player)
            }
            if player == nil && !failed {
                Button { Task { await start() } } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 30))
                        .frame(width: 66, height: 66)
                        .background(Color.black.opacity(0.45), in: Circle())
                }
                .accessibilityLabel("Play video")
            }
            if let feedbackIcon {
                Image(systemName: feedbackIcon)
                    .font(.system(size: 30))
                    .frame(width: 70, height: 70)
                    .background(Color(hex: 0x0D100B, opacity: 0.6), in: Circle())
                    .transition(.opacity)
            }
            if failed {
                VStack(spacing: 8) {
                    Text("Video couldn't play").font(.system(size: 14, weight: .semibold))
                    Button("Retry") { failed = false; Task { await start() } }.foregroundStyle(Palette.lime)
                }
                .padding()
                .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
            }
            if showsInfo {
                controls
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { togglePlay() }
        .onDisappear { stop() }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer()
            Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Text(subtitle).font(.system(size: 11)).foregroundStyle(Palette.muted).lineLimit(1)
            if player != nil {
                HStack(spacing: 10) {
                    Button { togglePlay() } label: {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.system(size: 16)).frame(width: 42, height: 42)
                    }
                    .accessibilityLabel(isPlaying ? "Pause" : "Play")
                    Text(Formatting.duration(current)).font(.system(size: 11)).monospacedDigit()
                    Slider(value: Binding(get: { current }, set: { seek(to: $0) }), in: 0...max(duration, 0.1))
                        .tint(Palette.lime)
                    Text(Formatting.duration(duration)).font(.system(size: 11)).monospacedDigit()
                    Menu {
                        ForEach([Float(0.5), 1, 1.5, 2], id: \.self) { value in
                            Button(value == 1 ? "Normal speed" : "\(value.formatted())× speed") { setSpeed(value) }
                        }
                    } label: {
                        Text("\(speed.formatted())×").font(.system(size: 12, weight: .semibold))
                    }
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 88)
        .padding(.bottom, MyRollTabBar.height + 30)
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, Color.black.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                .frame(height: 220)
                .allowsHitTesting(false)
        }
    }

    private func togglePlay() {
        guard let player else {
            Task { await start() }
            return
        }
        if isPlaying { player.pause() } else { player.rate = speed }
        isPlaying.toggle()
        let icon = isPlaying ? "play.fill" : "pause.fill"
        withAnimation { feedbackIcon = icon }
        Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            withAnimation { if feedbackIcon == icon { feedbackIcon = nil } }
        }
    }

    private func start() async {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        let item: AVPlayerItem? = await withCheckedContinuation { continuation in
            library.imageManager.requestPlayerItem(forVideo: asset, options: options) { item, _ in
                continuation.resume(returning: item)
            }
        }
        guard let item else {
            failed = true
            return
        }
        let newPlayer = AVPlayer(playerItem: item)
        duration = asset.duration
        let total = duration
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { time in
            let seconds = time.seconds
            DispatchQueue.main.async {
                current = seconds
                if total > 0, seconds >= total - 0.05 { isPlaying = false }
            }
        }
        player = newPlayer
        newPlayer.rate = speed
        isPlaying = true
    }

    private func seek(to seconds: Double) {
        current = seconds
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func setSpeed(_ value: Float) {
        speed = value
        if isPlaying { player?.rate = value }
    }

    private func stop() {
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        isPlaying = false
    }
}

/// AVPlayerLayer without built-in controls, so the stage's swipe gestures keep working on videos.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.isUserInteractionEnabled = false
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}
