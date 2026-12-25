import SwiftUI

/// The lock in a dark circle.
struct LockCircle: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: size * 0.4))
            .foregroundStyle(Palette.softWhite)
            .frame(width: size, height: size)
            .background(Palette.ink.opacity(0.87), in: Circle())
            .accessibilityHidden(true)
    }
}

/// "Locked" on Albums, just before "New album". Android equivalents: `LockedAlbumTile` and `LockedAlbumRow`.
struct LockedAlbumTile: View {
    enum Style { case regular, compact, row }

    let style: Style

    var body: some View {
        Group {
            if style == .row {
                HStack(spacing: 14) {
                    LockedStack(style: style).frame(width: 58, height: 58).padding(4)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Locked").scaledFont(14, weight: .heavy)
                        Text(LockedAuth.method).scaledFont(12).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 9)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    LockedStack(style: style)
                        .aspectRatio(1, contentMode: .fit)
                        .padding(.bottom, style == .compact ? 8 : 10)
                    Text("Locked").scaledFont(style == .compact ? 13 : 14, weight: .heavy)
                    Text(LockedAuth.method).scaledFont(style == .compact ? 11 : 12).foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                .padding(.horizontal, 4)
            }
        }
        .foregroundStyle(Palette.softWhite)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Up to three locked items, made so small and dark that nothing can be recognized.
private struct LockedStack: View {
    let style: LockedAlbumTile.Style
    @Environment(LockedStore.self) private var store

    private var corner: CGFloat { style == .regular ? 16 : 12 }
    private var spread: CGFloat { style == .regular ? 5 : 3 }
    private var badge: CGFloat { style == .regular ? 44 : style == .compact ? 34 : 28 }

    var body: some View {
        let shown = Array(store.items.prefix(3))
        ZStack {
            if shown.count > 2 { back(shown[2]).rotationEffect(.degrees(-7)).offset(x: -spread, y: 3) }
            if shown.count > 1 { back(shown[1]).rotationEffect(.degrees(6)).offset(x: spread, y: 3) }
            Palette.panel
                .overlay { if let first = shown.first { HiddenPreview(item: first) } }
                .clipShape(RoundedRectangle(cornerRadius: corner))
                .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
                .overlay { LockCircle(size: badge) }
        }
        .accessibilityHidden(true)
    }

    private func back(_ item: LockedItem) -> some View {
        Palette.panel
            .overlay { HiddenPreview(item: item) }
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .opacity(0.7)
    }
}

private struct HiddenPreview: View {
    let item: LockedItem

    var body: some View {
        LockedPicture(item: item, side: 16)
            .blur(radius: 18)
            .overlay(Color.black.opacity(0.6))
            .clipped()
    }
}

/// A locked photo, or the first picture of a locked video.
struct LockedPicture: View {
    let item: LockedItem
    let side: Int
    var fills = true
    @Environment(LockedStore.self) private var store
    @State private var picture: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().aspectRatio(contentMode: fills ? .fill : .fit)
                }
            }
            .clipped()
            .task(id: item.id) {
                let found = await store.thumbnail(of: item, side: side)
                if !Task.isCancelled { picture = found }
            }
    }
}

/// "Locked" in the "Move to album" sheet, as a card or a row.
struct LockedChoice: View {
    let asCard: Bool

    var body: some View {
        Group {
            if asCard {
                VStack(alignment: .leading, spacing: 6) {
                    LockCircle(size: 40)
                        .frame(maxWidth: .infinity)
                        .frame(height: 92)
                        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 12))
                    Text("Locked").scaledFont(12, weight: .medium)
                    Text(LockedAuth.method).scaledFont(10).foregroundStyle(Palette.muted)
                }
                .padding(8)
                .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 15))
            } else {
                HStack(spacing: 12) {
                    LockCircle(size: 36)
                        .frame(width: 52, height: 52)
                        .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Locked").scaledFont(14)
                        Text("Hidden behind \(LockedAuth.method == "Passcode" ? "your passcode" : LockedAuth.method)")
                            .scaledFont(11).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Image(systemName: "arrow.right").foregroundStyle(Palette.muted)
                }
            }
        }
        .foregroundStyle(Palette.softWhite)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Moves it to Locked")
    }
}
