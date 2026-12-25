import SwiftUI

/// A practice round on sample photos, with the swipes and buttons of the Sort tab. Android equivalent: `PracticeRound`.
struct PracticeStep: View {
    fileprivate struct Album: Identifiable {
        let name: String
        let cover: SampleImage
        var id: String { name }
    }

    private struct Message: Equatable {
        let id = UUID()
        let text: String
        var showsUndo = false
    }

    /// How a photo leaves after Favorite or Move.
    private enum Leaving: Equatable {
        case fade
        /// Into the album that sits this far from the middle.
        case fly(CGFloat)
    }

    // Swipe up from the deer; trash, restore, favorite and move the sunset; the rest is there to look at.
    private static let photos: [SampleImage] = [.deer, .sunset, .valley, .paintedHands, .lakeSit, .candles, .puppy, .catPuddle]
    private static let albums = [
        Album(name: "Trips", cover: .woodsWalk), Album(name: "Friends", cover: .sparklers), Album(name: "Pets", cover: .puppyBox),
    ]

    let onFinished: () -> Void

    @Environment(\.onboardingFrame) private var frame
    @Environment(\.staysStill) private var staysStill
    @State private var practice = PracticeRound(photoCount: PracticeStep.photos.count)
    @State private var offset = CGSize.zero
    @State private var dragDirection: PracticeRound.Direction?
    /// A photo is on its way, so new touches wait.
    @State private var isBusy = false
    @State private var leaving: Leaving?
    @State private var isGone = false
    @State private var showsHeart = false
    @State private var showsFreed = false
    @State private var showsAlbums = false
    @State private var showsDone = false
    @State private var message: Message?
    @GestureState private var isTouching = false

    private var isMoving: Bool { dragDirection != nil || leaving != nil }

    var body: some View {
        ZStack(alignment: .top) {
            Palette.stage
            SamplePhoto(photo: Self.photos[practice.nextPhoto], width: 1080)
                .frame(width: frame.width, height: frame.height)
                .offset(y: dragDirection == .vertical ? frame.height + offset.height : 0)
            card
            LinearGradient(stops: [
                .init(color: Palette.ink.opacity(0.55), location: 0), .init(color: .clear, location: 0.22),
                .init(color: .clear, location: 0.62), .init(color: Palette.ink.opacity(0.55), location: 1),
            ], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)

            OnboardingTopBar(step: .practice, onSkip: onFinished)
                .accessibilityHidden(showsAlbums || practice.isFinished)
            if let task = practice.task { hint(task) }
            freed
            rail
            bottom
            albumPicker
            if showsDone {
                PracticeDone(onFinished: onFinished).transition(.opacity)
            }
        }
        .onChange(of: practice.task) {
            if practice.isFinished { withAnimation(.linear(duration: 0.3)) { showsDone = true } }
            AccessibilityNotification.Announcement(practice.task?.hint ?? "You’re a pro.").post()
        }
        .task(id: message) {
            guard message != nil else { return }
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.standard(0.3)) { message = nil }
        }
        .task(id: showsFreed) {
            guard showsFreed else { return }
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.standard(0.25)) { showsFreed = false }
        }
    }

    // MARK: Photo

    private var card: some View {
        SamplePhoto(photo: Self.photos[practice.photo], width: 1080)
            .overlay { trashVeil }
            .overlay { if showsHeart { PracticeHeart() } }
            .frame(width: frame.width, height: frame.height)
            .clipShape(RoundedRectangle(cornerRadius: isMoving ? 28 : 0))
            .shadow(color: .black.opacity(isMoving ? 0.5 : 0), radius: 24)
            .animation(Motion.standard(0.25), value: isMoving)
            .scaleEffect(scale)
            .animation(.spring(response: 0.16, dampingFraction: 0.7), value: dragDirection)
            .rotationEffect(.degrees(rotation))
            .opacity(opacity)
            .offset(position)
            .contentShape(Rectangle())
            .gesture(drag)
            .onChange(of: isTouching) { if !isTouching { settleIfCancelled() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Practice photo")
            .accessibilityHint(practice.task?.hint ?? "")
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("practice-photo")
            .accessibilityHidden(showsAlbums || practice.isFinished)
            // VoiceOver can't use the swipes, so it offers the one being taught as an action.
            .accessibilityActions {
                if practice.task == .swipeUp { Button("Next photo") { run { await swipeUp() } } }
                if practice.task == .trash { Button("Move to Trash") { run { await trash() } } }
                if practice.task == .undo, practice.canUndo { Button("Undo") { run { await undo() } } }
            }
    }

    private var scale: CGFloat {
        switch leaving {
        case .fade: return isGone ? 1.04 : 1
        case .fly: return isGone ? 0.16 : 1
        case nil:
            if offset.width < -frame.width * 0.5 { return 0.9 }
            return dragDirection == nil ? 1 : 0.94
        }
    }

    private var rotation: Double {
        if case .fly? = leaving { return isGone ? -8 : 0 }
        return frame.width > 0 ? Double(offset.width / frame.width) * 12 : 0
    }

    private var opacity: Double {
        guard isGone, let leaving else { return 1 }
        return leaving == .fade ? 0 : 0.2
    }

    private var position: CGSize {
        if case .fly(let x)? = leaving { return isGone ? CGSize(width: x, height: 330) : .zero }
        return offset
    }

    private var trashVeil: some View {
        let strength = Motion.clamp(Double(-offset.width / 140))
        return ZStack {
            Palette.heart.opacity(0.35 * strength)
            Image(systemName: "trash").font(.system(size: 60, weight: .light)).foregroundStyle(.white).opacity(strength)
        }
        .allowsHitTesting(false)
    }

    // MARK: Swipes

    private var drag: some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                guard !isBusy, !showsAlbums, !practice.isFinished else { return }
                let moved = value.translation
                let direction = dragDirection ?? (abs(moved.height) >= abs(moved.width) ? .vertical : .horizontal)
                dragDirection = direction
                guard practice.allows(direction) else { return }
                switch direction {
                case .vertical: offset = CGSize(width: 0, height: min(moved.height, 0))
                case .horizontal: offset = CGSize(width: min(moved.width, frame.width * (practice.canUndo ? 0.45 : 0.15)), height: 0)
                }
            }
            .onEnded { _ in
                guard let dragDirection, !isBusy else { return }
                if dragDirection == .vertical, offset.height < -frame.height * 0.16 {
                    run { await swipeUp() }
                } else if dragDirection == .horizontal, offset.width < -frame.width * 0.24 {
                    run { await trash() }
                } else if dragDirection == .horizontal, offset.width > frame.width * 0.18, practice.canUndo {
                    run { await undo() }
                } else {
                    settle()
                }
            }
    }

    /// Does one thing at a time, and lets go of the photo afterwards.
    private func run(_ action: @escaping () async -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            await action()
            settle()
            isBusy = false
        }
    }

    private func settle() {
        dragDirection = nil
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { offset = .zero }
    }

    /// iOS can take a touch away without ending it, for example when a call comes in.
    private func settleIfCancelled() {
        Task {
            try? await Task.sleep(nanoseconds: 100_000_000)
            if dragDirection != nil, !isBusy, !isTouching { settle() }
        }
    }

    private func animate(_ seconds: Double, _ change: @escaping () -> Void) async {
        guard !staysStill else { return change() }
        withAnimation(Motion.glide(seconds), change)
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// Lets a change without motion reach the screen, so the animation that follows doesn't include it.
    private func drawOnce() async { try? await Task.sleep(nanoseconds: 30_000_000) }

    private func swipeUp() async {
        dragDirection = .vertical
        await animate(0.3) { offset = CGSize(width: 0, height: -frame.height) }
        // The next photo takes the card's place and the card goes back in the same moment, so nothing flashes.
        practice.swipeUp()
        offset = .zero
        await drawOnce()
    }

    private func trash() async {
        Haptics.tick()
        dragDirection = .horizontal
        await animate(0.32) { offset = CGSize(width: -frame.width * 1.3, height: 0) }
        practice.trash()
        offset = .zero
        await drawOnce()
        withAnimation(Motion.standard(0.15)) { showsFreed = true }
        show("Trashed")
    }

    /// The trashed photo comes back in from the left.
    private func undo() async {
        dragDirection = .horizontal
        practice.undo()
        offset = CGSize(width: -frame.width * 1.1, height: 0)
        await drawOnce()
        await animate(0.38) { offset = .zero }
        show("Restored")
    }

    private func show(_ text: String, undo: Bool = false) {
        withAnimation(Motion.standard(0.26)) { message = Message(text: text, showsUndo: undo) }
    }

    // MARK: Buttons on the right

    private var rail: some View {
        VStack(spacing: 7) {
            RailButton(icon: practice.isFavorite ? "heart.fill" : "heart", title: "Favorite",
                       tint: practice.isFavorite ? Palette.heart : Palette.softWhite, background: .clear) { favorite() }
                .background(alignment: .top) { pulse(on: .favorite) }
                .accessibilityAddTraits(practice.isFavorite ? .isSelected : [])
                .accessibilityIdentifier("practice-favorite")
            RailButton(icon: ProFeature.tags.icon, title: "Tag", background: .clear) {}
                .accessibilityHidden(true)
            RailButton(icon: ProFeature.albums.icon, title: "Move", background: .clear) {
                guard !isBusy else { return }
                withAnimation(Motion.glide(0.4)) { showsAlbums = true }
            }
            .background(alignment: .top) { pulse(on: .move) }
            .accessibilityIdentifier("practice-move")
            RailButton(icon: "square.and.arrow.up", title: "Share", background: .clear) {}
                .accessibilityHidden(true)
            RailButton(icon: "arrow.uturn.backward", title: "Undo", background: .clear) { run { await undo() } }
                .disabled(!practice.canUndo)
                .opacity(practice.canUndo ? 1 : 0.45)
        }
        .padding(.trailing, 10)
        .padding(.bottom, frame.bottom + 140)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .accessibilityHidden(showsAlbums || practice.isFinished)
    }

    @ViewBuilder
    private func pulse(on task: PracticeTask) -> some View {
        if practice.task == task, !showsAlbums {
            Loop { time in
                let ring = Motion.loop(time, every: 1.2)
                let side = 48 + 32 * CGFloat(ring)
                Circle()
                    .fill(Palette.lime.opacity(0.6 * (1 - ring)))
                    .frame(width: side, height: side)
            }
            .frame(width: 48, height: 48)
            .allowsHitTesting(false)
        }
    }

    private func favorite() {
        guard !isBusy, !practice.isFinished else { return }
        Haptics.tick()
        practice.toggleFavorite()
        guard practice.isFavorite else { return }
        show("Added to Favorites")
        guard practice.task == .favorite else { return }
        run {
            showsHeart = true
            try? await Task.sleep(nanoseconds: 750_000_000)
            await leave(.fade, completing: .favorite)
            showsHeart = false
        }
    }

    private func move(to album: Album, at index: Int) {
        guard !isBusy else { return }
        Haptics.tick()
        withAnimation(Motion.standard(0.3)) { showsAlbums = false }
        show("Moved to \(album.name)", undo: true)
        run { await leave(.fly(CGFloat(index - 1) * 110), completing: .move) }
    }

    private func leave(_ how: Leaving, completing task: PracticeTask) async {
        leaving = how
        await animate(0.48) { isGone = true }
        practice.leave(completing: task)
        leaving = nil
        isGone = false
        await drawOnce()
    }

    // MARK: Around the photo

    private func hint(_ task: PracticeTask) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(PracticeTask.allCases, id: \.rawValue) { dot in
                    Capsule()
                        .fill(dot.rawValue < task.rawValue ? Palette.lime : dot == task ? Palette.softWhite : Palette.softWhite.opacity(0.3))
                        .frame(width: dot == task ? 22 : 8, height: 8)
                }
            }
            .animation(Motion.standard(0.3), value: task)
            .accessibilityHidden(true)
            ZStack {
                PracticeHint(task: task)
                    .id(task)
                    .transition(.asymmetric(insertion: .offset(y: 21).combined(with: .opacity), removal: .offset(y: -21).combined(with: .opacity)))
            }
            .animation(.spring(response: 0.31, dampingFraction: 1), value: task)
        }
        .padding(.top, frame.top + 48)
        .allowsHitTesting(false)
        .accessibilityHidden(showsAlbums)
    }

    /// Trash in MyRoll for iPhone frees space only once it is emptied, so this says "to free up", not "freed".
    @ViewBuilder
    private var freed: some View {
        if showsFreed {
            Text("3.1 MB to free up")
                .scaledFont(13, weight: .heavy)
                .foregroundStyle(Palette.onLime)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Palette.lime, in: RoundedRectangle(cornerRadius: 14))
                .pop()
                .padding(.top, frame.top + 152)
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }

    private var bottom: some View {
        VStack(spacing: 10) {
            if let message {
                HStack {
                    Text(message.text)
                        .scaledFont(15, weight: .bold)
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if message.showsUndo {
                        // Only shows where Undo is in the real app.
                        Text("Undo").scaledFont(15, weight: .heavy).foregroundStyle(Palette.ink.opacity(0.55)).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 52)
                .background(Palette.softWhite, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 22)
                .transition(.offset(y: 17).combined(with: .opacity))
            }
            OnboardingTabBar(selected: .sort)
        }
        .padding(.bottom, frame.bottom)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
    }

    // MARK: Albums

    @ViewBuilder
    private var albumPicker: some View {
        if showsAlbums {
            Palette.ink.opacity(0.45)
                .contentShape(Rectangle())
                .onTapGesture { closeAlbums() }
                .accessibilityHidden(true)
                .transition(.opacity)
            VStack(alignment: .leading, spacing: 14) {
                Capsule().fill(Palette.panelRaised).frame(width: 40, height: 4).frame(maxWidth: .infinity)
                Text("Move to").scaledFont(17, weight: .heavy).accessibilityAddTraits(.isHeader)
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Self.albums.indices, id: \.self) { index in
                        PracticeAlbum(album: Self.albums[index]) { move(to: Self.albums[index], at: index) }
                    }
                }
                Text("Tip: hold Move to drop into a recent album.").scaledFont(12).foregroundStyle(Palette.muted)
            }
            .foregroundStyle(Palette.softWhite)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, frame.bottom + 36)
            .background(Palette.panel, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
            .frame(maxHeight: .infinity, alignment: .bottom)
            .transition(.move(edge: .bottom))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { closeAlbums() }
        }
    }

    private func closeAlbums() { withAnimation(Motion.standard(0.3)) { showsAlbums = false } }
}

private struct PracticeAlbum: View {
    let album: PracticeStep.Album
    let onChoose: () -> Void

    var body: some View {
        Button(action: onChoose) {
            VStack(alignment: .leading, spacing: 8) {
                SamplePhoto(photo: album.cover, width: 360)
                    .frame(height: 100)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .background {
                        Loop { time in
                            let ring = Motion.loop(time, every: 1.2)
                            RoundedRectangle(cornerRadius: 16 + 16 * CGFloat(ring))
                                .fill(Palette.lime.opacity(0.6 * (1 - ring)))
                                .padding(-16 * CGFloat(ring))
                        }
                    }
                Text(album.name).scaledFont(14, weight: .bold).foregroundStyle(Palette.softWhite)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(FlatButtonStyle())
        .accessibilityLabel(album.name)
        .accessibilityIdentifier("practice-album-\(album.name)")
    }
}

/// What to do now. Its arrow nudges the way to swipe.
private struct PracticeHint: View {
    let task: PracticeTask

    var body: some View {
        HStack(spacing: 10) {
            Loop { time in
                let nudge = -7 * CGFloat(Motion.swing(time, every: 0.6))
                Image(systemName: task.icon)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Palette.lime)
                    .frame(width: 20, height: 20)
                    .offset(x: task == .trash ? nudge : task == .undo ? -nudge : 0, y: task == .swipeUp ? nudge : 0)
            }
            Text(task.hint).scaledFont(16, weight: .heavy).kerning(-0.3)
        }
        .foregroundStyle(Palette.softWhite)
        .padding(.horizontal, 18)
        .frame(minHeight: 42)
        .background(Palette.ink.opacity(0.55), in: Capsule())
        .overlay { Capsule().strokeBorder(Palette.softWhite.opacity(0.12)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(task.hint)
        .accessibilityIdentifier("practice-hint")
    }
}

/// A big heart and one ring around it.
private struct PracticeHeart: View {
    @State private var spread = 0.0

    var body: some View {
        ZStack {
            PracticeRing(spread: spread)
            Image(systemName: "heart.fill").font(.system(size: 104)).foregroundStyle(Palette.heart).popBig(seconds: 0.5)
        }
        .frame(width: 200, height: 200)
        .onAppear { withAnimation(.linear(duration: 0.7)) { spread = 1 } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PracticeRing: View, Animatable {
    var spread: Double

    var animatableData: Double {
        get { spread }
        set { spread = newValue }
    }

    var body: some View {
        Circle()
            .strokeBorder(Palette.heart, lineWidth: 6)
            .scaleEffect(0.2 + 1.4 * spread)
            .opacity(spread < 0.7 ? 1 : 1 - (spread - 0.7) / 0.3)
    }
}

/// "You're a pro." with confetti. Android equivalent: `DoneScreen`.
private struct PracticeDone: View {
    let onFinished: () -> Void

    @Environment(\.onboardingFrame) private var frame
    @Environment(\.staysStill) private var staysStill
    @State private var burst = 0.0

    var body: some View {
        ZStack(alignment: .top) {
            Palette.ink.contentShape(Rectangle())
            VStack(spacing: 0) {
                ZStack {
                    PracticeConfetti(progress: staysStill ? 0 : burst)
                    Image(systemName: "checkmark")
                        .font(.system(size: 50, weight: .bold))
                        .foregroundStyle(Palette.onLime)
                        .frame(width: 120, height: 120)
                        .background(Palette.lime, in: Circle())
                        .popBig(seconds: 0.55)
                }
                .frame(width: 120, height: 120)
                .accessibilityHidden(true)
                Text("You’re a pro.")
                    .scaledFont(34, weight: .black)
                    .kerning(-1.4)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 30)
                    .rise(delay: 0.25, seconds: 0.5)
                Text("Scroll · Trash · Favorite · Move")
                    .scaledFont(15)
                    .foregroundStyle(Palette.muted)
                    .padding(.top, 10)
                    .rise(delay: 0.35, seconds: 0.5)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 22)
            // Android's distance on its own screen height, so smaller iPhones keep the same balance.
            .padding(.top, frame.top + 226 * min(frame.height / 844, 1))
            VoltButton(title: "Continue", action: onFinished)
                .accessibilityIdentifier("practice-continue")
                .rise(delay: 0.5, seconds: 0.5)
                .padding(.horizontal, 22)
                .padding(.bottom, frame.bottom + 44)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .foregroundStyle(Palette.softWhite)
        .onAppear { withAnimation(.linear(duration: 1.1).delay(0.15)) { burst = 1 } }
    }
}

private struct PracticeConfetti: View, Animatable {
    private static let colors = [Palette.lime, Palette.heart, Palette.softWhite, Palette.lime]

    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let part = Motion.glideCurve.value(at: progress)
        ZStack {
            ForEach(0..<16, id: \.self) { piece in
                let angle = Double(piece) / 16 * 2 * Double.pi
                let distance = Double(120 + (piece % 3) * 40) * part
                RoundedRectangle(cornerRadius: piece % 2 == 1 ? 6 : 2)
                    .fill(Self.colors[piece % 4])
                    .frame(width: 12, height: 12)
                    .rotationEffect(.degrees(Double(piece * 47) * part))
                    .offset(x: CGFloat(cos(angle) * distance), y: CGFloat(sin(angle) * distance))
            }
        }
        .opacity(progress == 0 ? 0 : 1 - part)
    }
}
