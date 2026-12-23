import AVFoundation
import Photos
import SwiftUI

/// Loads a PhotoKit image at the size it is shown. Android equivalent: `MediaThumbnail` + `BitmapMemoryCache`.
struct AssetImage: View {
    let asset: PHAsset
    var contentMode: ContentMode = .fill
    /// Size in points. Nil means "fill the screen" (used by the full-screen viewer).
    var pointSize: CGSize? = CGSize(width: 140, height: 140)
    /// Longest side in pixels when filling the screen. Raised while zoomed in, for a sharp picture.
    var longestSide: CGFloat = 2400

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
            } else if pointSize == nil {
                // The viewer's own dark background, so a photo never flashes gray.
                Color.clear
            } else {
                Palette.panelRaised
            }
        }
        .onAppear { load() }
        .onDisappear { cancel() }
        .onChange(of: asset.localIdentifier) { load() }
        .onChange(of: asset.modificationDate) { load(force: true) }
        .onChange(of: longestSide) { if pointSize == nil { load(force: true) } }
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
            let longest = Double(longestSide)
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
        ) { result, info in
            guard let result else { return }
            let isPreview = info?[PHImageResultIsDegradedKey] as? Bool ?? false
            DispatchQueue.main.async {
                // While a sharper copy loads, keep the one already showing.
                if isPreview, loadedID == id, image != nil { return }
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


/// Square grid cell, Android `MediaGrid` cell: radius 8, video pill bottom-right, lime heart top-right,
/// selection ring + check circle top-left while selecting.
struct MediaThumbnail: View {
    let item: MediaItem
    var isSelecting = false
    var isSelected = false
    var cornerRadius: CGFloat = 8

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { AssetImage(asset: item.asset) }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(alignment: .bottomTrailing) {
                if item.isVideo {
                    HStack(spacing: 3) {
                        Image(systemName: "play.fill").scaledFont(8).foregroundStyle(Palette.lime)
                        Text(Formatting.duration(item.duration)).scaledFont(9, weight: .medium)
                    }
                    .foregroundStyle(Palette.softWhite)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(Palette.ink.opacity(0.8), in: RoundedRectangle(cornerRadius: 6))
                    .padding(5)
                }
            }
            .overlay(alignment: .topTrailing) {
                if item.isFavorite && !isSelecting {
                    Image(systemName: "heart.fill")
                        .scaledFont(12)
                        .foregroundStyle(Palette.lime)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .padding(6)
                }
            }
            .overlay(alignment: .topLeading) {
                if isSelecting {
                    ZStack {
                        Circle().fill(isSelected ? Palette.lime : Color.black.opacity(0.4))
                        if isSelected {
                            Image(systemName: "checkmark").scaledFont(11, weight: .bold).foregroundStyle(Palette.ink)
                        } else {
                            Circle().strokeBorder(.white, lineWidth: 1.5)
                        }
                    }
                    .frame(width: 22, height: 22)
                    .padding(6)
                }
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Palette.lime, lineWidth: 2.5)
                }
            }
            .contentShape(Rectangle())
            .accessibilityLabel(item.isVideo ? "Video" : "Photo")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Album cover in a rounded square, or `height` tall.
struct AlbumCover: View {
    let album: MediaAlbum
    var cornerRadius: CGFloat = 19
    var height: CGFloat? = nil

    var body: some View {
        Group {
            if let height {
                Color.clear.frame(height: height)
            } else {
                Color.clear.aspectRatio(1, contentMode: .fit)
            }
        }
        .overlay { AlbumCoverImage(album: album) }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

/// The cover the user chose, the newest photo, or a symbol. Fills the space it gets.
struct AlbumCoverImage: View {
    let album: MediaAlbum

    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata

    private var asset: PHAsset? {
        if let id = metadata.coverID(for: album.id), let item = library.itemsByID[id] { return item.asset }
        return album.cover
    }

    var body: some View {
        if let asset {
            AssetImage(asset: asset, pointSize: CGSize(width: 240, height: 240))
        } else {
            ZStack {
                Palette.panelRaised
                Image(systemName: album.isShared ? "person.2.fill" : "play.rectangle.on.rectangle")
                    .font(.title2)
                    .foregroundStyle(Palette.lime)
            }
        }
    }
}

/// The user's photo, or the first letter of their name. Used on You and in the tab bar.
struct ProfileAvatar: View {
    /// Changes that are not saved yet, on Edit profile.
    struct Draft: Equatable {
        var name: String
        var photoID: String?
    }

    let size: CGFloat
    var draft: Draft? = nil
    @Environment(PhotoLibrary.self) private var library
    @Environment(MetadataStore.self) private var metadata
    @AppStorage("profileName") private var profileName = ""

    var body: some View {
        ZStack {
            Palette.panelRaised
            if let id = draft.map(\.photoID) ?? metadata.avatarID, let item = library.itemsByID[id] {
                AssetImage(asset: item.asset, pointSize: CGSize(width: size, height: size))
            } else {
                Text(String((draft?.name ?? profileName).trimmingCharacters(in: .whitespaces).first ?? "Y").uppercased())
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(Palette.softWhite)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(Palette.softWhite.opacity(0.12), lineWidth: 1) }
    }
}
