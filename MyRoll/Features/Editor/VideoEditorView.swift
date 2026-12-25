import AVFoundation
import Observation
import Photos
import SwiftUI

/// Plays the chosen part of a video over and over while it is edited.
@MainActor
@Observable
final class VideoEditorModel {
    let item: MediaItem
    let player = AVPlayer()
    var edit = VideoEdit() {
        didSet {
            guard edit.isMuted != oldValue.isMuted else { return }
            player.isMuted = edit.isMuted
            let hasSound = !edit.isMuted
            Task { await StageAudio.use(sound: hasSound) }
        }
    }
    /// Size of the picture as it is shown. Nil until the video is open.
    private(set) var size: CGSize?
    private(set) var duration = 0.0
    private(set) var isPlaying = false
    private(set) var isSaving = false
    private(set) var progress = 0.0
    var errorMessage: String?

    @ObservationIgnored private var input: PHContentEditingInput?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var saveTask: Task<Bool, Never>?

    init(item: MediaItem) { self.item = item }

    func open() async {
        guard input == nil else { return }
        do {
            let input = try await EditSaver.open(item.asset)
            guard let video = input.audiovisualAsset, let track = try await video.loadTracks(withMediaType: .video).first else { throw EditError.cannotOpen }
            let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
            let shown = CGRect(origin: .zero, size: natural).applying(transform)
            duration = try await video.load(.duration).seconds
            self.input = input
            size = CGSize(width: abs(shown.width), height: abs(shown.height))
            player.replaceCurrentItem(with: AVPlayerItem(asset: video))
            player.actionAtItemEnd = .pause
            timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
                MainActor.assumeIsolated { self?.follow(time.seconds) }
            }
            // Heard even when the phone is set to silent, like in the viewer.
            await StageAudio.use(sound: true)
            play()
        } catch {
            errorMessage = (error as? EditError)?.errorDescription ?? EditError.cannotOpen.errorDescription
        }
    }

    func close() {
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player.replaceCurrentItem(with: nil)
        StageAudio.release()
    }

    private func follow(_ time: Double) {
        guard isPlaying else { return }
        if time >= edit.end * duration - 0.05 || time < edit.start * duration - 0.2 { seekToStart() }
    }

    func seekToStart() {
        player.seek(to: CMTime(seconds: edit.start * duration, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        if isPlaying { player.play() }
    }

    func show(_ position: Double) {
        pause()
        player.seek(to: CMTime(seconds: position * duration, preferredTimescale: 600), toleranceBefore: CMTime(value: 1, timescale: 10), toleranceAfter: CMTime(value: 1, timescale: 10))
    }

    func play() {
        isPlaying = true
        player.play()
    }

    func pause() {
        isPlaying = false
        player.pause()
    }

    func reset() {
        edit = VideoEdit()
        seekToStart()
    }

    /// True when the edit is in the library.
    func save(_ mode: EditSaveMode, album: MediaAlbum?) async -> Bool {
        guard let input, edit.hasChanges, !isSaving else { return false }
        pause()
        isSaving = true
        progress = 0
        errorMessage = nil
        let task = Task { [edit, item] () -> Bool in
            do {
                try await EditSaver.saveVideo(edit, of: item, input: input, mode: mode, album: album) { self.progress = $0 }
                return true
            } catch is CancellationError {
                self.errorMessage = "Nothing was saved. The original is unchanged."
            } catch {
                self.errorMessage = (error as? EditError)?.errorDescription ?? "Your edit couldn't be saved. The original is unchanged. \(error.localizedDescription)"
            }
            return false
        }
        saveTask = task
        let saved = await task.value
        isSaving = false
        return saved
    }

    func cancelSaving() { saveTask?.cancel() }
}

/// Trim, rotate and mute. Android equivalent: `VideoEditorDialog`.
struct VideoEditorView: View {
    let album: MediaAlbum?
    let onSaved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: VideoEditorModel
    @State private var asksToSave = false
    @State private var asksToDiscard = false

    init(item: MediaItem, album: MediaAlbum?, onSaved: @escaping (String) -> Void) {
        _model = State(initialValue: VideoEditorModel(item: item))
        self.album = album
        self.onSaved = onSaved
    }

    var body: some View {
        VStack(spacing: 0) {
            EditorTopBar(
                hasChanges: model.edit.hasChanges, isBusy: model.isSaving,
                onClose: { if model.edit.hasChanges { asksToDiscard = true } else { dismiss() } },
                onReset: { model.reset() },
                onSaveCopy: { save(.copy) },
                onSave: {
                    model.pause()
                    asksToSave = true
                }
            )
            picture.padding(.horizontal, 18).padding(.vertical, 10)
            VStack(spacing: 8) {
                trim
                HStack(spacing: 12) {
                    EditorToolButton(icon: "rotate.right", title: model.edit.quarterTurns == 0 ? "Rotate" : "\(model.edit.quarterTurns * 90)°",
                                     isMarked: model.edit.quarterTurns != 0) {
                        withAnimation(.easeInOut(duration: 0.2)) { model.edit.quarterTurns = (model.edit.quarterTurns + 1) % 4 }
                    }
                    .accessibilityLabel("Rotate 90 degrees clockwise. Now \(model.edit.quarterTurns * 90) degrees.")
                    EditorToolButton(icon: model.edit.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", title: model.edit.isMuted ? "Muted" : "Mute",
                                     isSelected: model.edit.isMuted) { model.edit.isMuted.toggle() }
                        .accessibilityIdentifier("editor-mute")
                }
                message.frame(minHeight: 44)
            }
            .padding(.horizontal, 16)
            .disabled(model.size == nil)
        }
        .task { await model.open() }
        .onDisappear { model.close() }
        .onChange(of: scenePhase) { if scenePhase != .active { model.pause() } }
        .editorQuestions(asksToSave: $asksToSave, asksToDiscard: $asksToDiscard, item: model.item, onSave: save) { dismiss() }
    }

    private func save(_ mode: EditSaveMode) {
        Task {
            guard await model.save(mode, album: album) else { return }
            onSaved(mode == .copy ? "Saved" : "Updated")
            dismiss()
        }
    }

    private var picture: some View {
        GeometryReader { geo in
            if let size = model.size {
                let fitted = EditFrame.fitted(size, in: geo.size).size
                let isSideways = model.edit.quarterTurns % 2 == 1
                let scale = isSideways ? min(geo.size.width / max(fitted.height, 1), geo.size.height / max(fitted.width, 1)) : 1
                Button { if model.isPlaying { model.pause() } else { model.play() } } label: {
                    ZStack {
                        PlayerLayerView(player: model.player)
                            .frame(width: fitted.width, height: fitted.height)
                            .rotationEffect(.degrees(Double(model.edit.quarterTurns) * 90))
                            .scaleEffect(scale)
                        if !model.isPlaying, !model.isSaving {
                            Image(systemName: "play.fill")
                                .font(.system(size: 24))
                                .frame(width: 56, height: 56)
                                .background(Color.black.opacity(0.53), in: Circle())
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isPlaying ? "Pause video" : "Play video")
                .accessibilityIdentifier("editor-video")
            } else if model.errorMessage == nil {
                ProgressView().tint(Palette.lime).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var trim: some View {
        let edit = model.edit, duration = model.duration
        return VStack(alignment: .leading, spacing: 4) {
            Text("Trim").scaledFont(12).foregroundStyle(Palette.muted)
            TrimSlider(start: edit.start, end: edit.end, duration: duration) { start, end in
                model.edit.trim(start: start, end: end, duration: duration)
                model.show(start == nil ? model.edit.end : model.edit.start)
            }
            HStack {
                Text(Formatting.duration(edit.start * duration)).foregroundStyle(Palette.muted)
                Spacer()
                Text("\(Formatting.duration((edit.end - edit.start) * duration)) selected").fontWeight(.semibold)
                Spacer()
                Text(Formatting.duration(edit.end * duration)).foregroundStyle(Palette.muted)
            }
            .scaledFont(11)
        }
    }

    @ViewBuilder
    private var message: some View {
        if model.isSaving {
            HStack(spacing: 8) {
                ProgressView(value: min(max(model.progress, 0), 1)).tint(Palette.lime).frame(width: 80)
                Text("Saving \(Int(model.progress * 100))%").foregroundStyle(Palette.muted)
                Button("Cancel") { model.cancelSaving() }.fontWeight(.semibold).frame(minHeight: 44)
            }
            .scaledFont(12)
        } else if let error = model.errorMessage {
            Text(error).scaledFont(11).foregroundStyle(Palette.error).lineLimit(3)
        } else {
            Color.clear.frame(height: 44)
        }
    }
}

/// A line with a handle at each end of the part to keep.
private struct TrimSlider: View {
    private static let handle: CGFloat = 24

    let start: Double
    let end: Double
    let duration: Double
    /// One of the two is nil.
    let onChange: (_ start: Double?, _ end: Double?) -> Void

    var body: some View {
        GeometryReader { geo in
            let length = max(geo.size.width - Self.handle, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.panelRaised).frame(height: 4).padding(.horizontal, Self.handle / 2)
                Capsule().fill(Palette.lime)
                    .frame(width: max(length * (end - start), 0), height: 4)
                    .offset(x: Self.handle / 2 + length * start)
                thumb("Start", start, length) { onChange($0, nil) }
                thumb("End", end, length) { onChange(nil, $0) }
            }
            .frame(height: geo.size.height)
            .coordinateSpace(name: "trim")
        }
        .frame(height: 44)
    }

    private func thumb(_ title: String, _ position: Double, _ length: CGFloat, move: @escaping (Double) -> Void) -> some View {
        Circle()
            .fill(Palette.softWhite)
            .frame(width: Self.handle, height: Self.handle)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .offset(x: length * position - (44 - Self.handle) / 2)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("trim")).onChanged { value in
                move((value.location.x - Self.handle / 2) / length)
            })
            .accessibilityElement()
            .accessibilityLabel("\(title) of the video")
            .accessibilityValue(Formatting.duration(position * duration))
            .accessibilityAdjustableAction { direction in
                let step = 1 / max(duration, 1)
                move(position + (direction == .increment ? step : -step))
            }
    }
}
