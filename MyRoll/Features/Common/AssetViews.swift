import AVKit
import Photos
import SwiftUI

/// Loads a PhotoKit image at the size it is shown. Android equivalent: `MediaThumbnail` + `BitmapMemoryCache`.
struct AssetImage: View {
    let asset: PHAsset
    var contentMode: ContentMode = .fill
    /// Size in points. Nil means "fill the screen" (used by the full-screen viewer).
    var pointSize: CGSize? = CGSize(width: 140, height: 140)

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID?
    @State private var loadedID: String?

    var body: some View {
        Group {
            if let image {
                if contentMode == .fill {
                    Color.clear.overlay {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                    .clipped()
                } else {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            } else {
                Palette.panelRaised
            }
        }
        .onAppear { load() }
        .onDisappear { cancel() }
        .onChange(of: asset.localIdentifier) { load() }
        .onChange(of: asset.modificationDate) { load(force: true) }
    }

    private var targetSize: CGSize {
        if let pointSize {
            return CGSize(width: pointSize.width * displayScale, height: pointSize.height * displayScale)
        }
        return PHImageManagerMaximumSize
    }

    private func load(force: Bool = false) {
        if !force, loadedID == asset.localIdentifier, image != nil { return }
        cancel()
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = pointSize == nil ? .exact : .fast
        options.isNetworkAccessAllowed = true
        let id = asset.localIdentifier
        let size: CGSize
        if pointSize == nil {
            // Full screen: cap at a sensible size instead of loading huge originals.
            let longest = 2400.0
            let w = Double(asset.pixelWidth), h = Double(asset.pixelHeight)
            let scale = min(1, longest / max(max(w, h), 1))
            size = CGSize(width: w * scale, height: h * scale)
        } else {
            size = targetSize
        }
        requestID = library.imageManager.requestImage(
            for: asset,
            targetSize: size,
            contentMode: contentMode == .fill ? .aspectFill : .aspectFit,
            options: options
        ) { result, _ in
            guard let result else { return }
            DispatchQueue.main.async {
                image = result
                loadedID = id
            }
        }
    }

    private func cancel() {
        if let requestID { library.imageManager.cancelImageRequest(requestID) }
        requestID = nil
    }
}

/// Plays a PhotoKit video when `isActive`, otherwise shows its poster frame.
struct AssetVideoPlayer: View {
    let asset: PHAsset
    let isActive: Bool

    @Environment(PhotoLibrary.self) private var library
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            AssetImage(asset: asset, contentMode: .fit, pointSize: nil)
            if let player, isActive {
                VideoPlayer(player: player)
            }
            if failed {
                VStack(spacing: 8) {
                    Text("Video couldn't play").font(.headline)
                    Button("Retry") { failed = false; Task { await prepare() } }
                        .foregroundStyle(Palette.lime)
                }
                .padding()
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .task(id: isActive) {
            if isActive {
                await prepare()
                player?.play()
            } else {
                player?.pause()
            }
        }
        .onDisappear { player?.pause() }
    }

    private func prepare() async {
        guard player == nil else { return }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        let item: AVPlayerItem? = await withCheckedContinuation { continuation in
            library.imageManager.requestPlayerItem(forVideo: asset, options: options) { item, _ in
                continuation.resume(returning: item)
            }
        }
        if let item {
            player = AVPlayer(playerItem: item)
        } else {
            failed = true
        }
    }
}

/// Square thumbnail used in every grid.
struct MediaThumbnail: View {
    let item: MediaItem
    var isSelected = false

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { AssetImage(asset: item.asset) }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 4) {
                    if item.isVideo {
                        Image(systemName: "play.fill").font(.system(size: 9))
                        Text(Formatting.duration(item.duration)).font(.system(size: 10, weight: .semibold))
                    }
                    Spacer(minLength: 0)
                    if item.isFavorite {
                        Image(systemName: "heart.fill").font(.system(size: 10)).foregroundStyle(Palette.lime)
                    }
                }
                .foregroundStyle(.white)
                .padding(5)
                .shadow(color: .black.opacity(0.6), radius: 2)
            }
            .overlay {
                if isSelected {
                    Rectangle().strokeBorder(Palette.lime, lineWidth: 3)
                }
            }
            .contentShape(Rectangle())
    }
}

/// Album cover with a fallback icon.
struct AlbumCover: View {
    let album: MediaAlbum

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let cover = album.cover {
                    AssetImage(asset: cover, pointSize: CGSize(width: 200, height: 200))
                } else {
                    ZStack {
                        Palette.panelRaised
                        Image(systemName: "photo.on.rectangle").font(.title2).foregroundStyle(Palette.muted)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}
