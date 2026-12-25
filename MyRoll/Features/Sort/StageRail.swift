import SwiftUI

/// Icon with a label below, on the right side of the sorter (Android `ViewerRailButton`).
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
                    .scaledFont(21)
                    .foregroundStyle(tint)
                    .frame(width: size, height: size)
                    .background(background, in: Circle())
                Text(title).scaledFont(10, weight: .medium).foregroundStyle(Palette.softWhite)
                    // Readable on a bright photo too.
                    .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
            }
            .shadow(color: .black.opacity(0.35), radius: 4)
            // Without a background, only the thin lines of the icon would react to a tap.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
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
                    .scaledFont(20)
                    .foregroundStyle(Palette.lime)
                    .frame(width: 50, height: 50)
                    .background(Palette.panelRaised, in: Circle())
            }
            Button(action: onClose) {
                Image(systemName: "xmark").scaledFont(12, weight: .semibold).frame(width: 30, height: 30)
            }
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .background(Palette.panel.opacity(0.95), in: Capsule())
        .shadow(color: .black.opacity(0.5), radius: 12)
    }

    private func target<Content: View>(id: String, title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 3) {
            content()
                .overlay(Circle().strokeBorder(Palette.lime, lineWidth: hovered == id ? 2 : 0))
                .scaleEffect(hovered == id ? 1.08 : 1)
            Text(title).scaledFont(9).lineLimit(1)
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
