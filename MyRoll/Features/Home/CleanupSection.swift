import SwiftUI

/// One suggestion in the Clean up row.
struct CleanupSuggestion: Identifiable {
    let id: String
    let title: String
    let meta: String
    /// Puts the biggest cleanup first.
    let bytes: Int64
    let previews: [MediaItem]
    let route: HomeRoute
}

/// "Clean up": swipeable cards, biggest first. Shows nothing when there is nothing to suggest.
/// Android equivalent: `CleanupRow`.
struct CleanupSection: View {
    /// An album needs at least this many items before it's worth suggesting.
    private static let minAlbumItems = 20

    let review: GalleryReview
    let seed: Int
    let onOpen: (HomeRoute) -> Void

    @Environment(PhotoLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @State private var suggestions: [CleanupSuggestion] = []
    @State private var card: String?

    var body: some View {
        Group {
            if suggestions.isEmpty {
                // Keeps the task below alive while there is nothing to show.
                Color.clear.frame(height: 0).padding(.top, -22)
            } else {
                content
            }
        }
        .task(id: "\(library.revision)|\(router.selectedTab == .home)|\(review.version)") {
            guard router.selectedTab == .home else { return }
            await load()
        }
        .onChange(of: seed) { card = suggestions.first?.id }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Clean up").scaledFont(18, weight: .bold).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(review.isChecking ? "Checking…" : suggestions.count > 1 ? "Biggest first" : "")
                    .scaledFont(13)
                    .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            if suggestions.count == 1 {
                CleanupCard(suggestion: suggestions[0]) { onOpen(suggestions[0].route) }.padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions) { suggestion in
                            CleanupCard(suggestion: suggestion) { onOpen(suggestion.route) }
                                .containerRelativeFrame(.horizontal) { width, _ in width * 0.84 }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $card)
                dots.padding(.top, 10)
            }

            if let skipped = review.findings?.skipped, skipped > 0 {
                Text("Some items couldn’t be checked. Review suggestions before changing anything.")
                    .scaledFont(11)
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
        }
    }

    private var dots: some View {
        HStack(spacing: 5) {
            ForEach(suggestions) { suggestion in
                let isCurrent = suggestion.id == (card ?? suggestions.first?.id)
                Capsule()
                    .fill(isCurrent ? Palette.lime : Palette.panelRaised)
                    .frame(width: isCurrent ? 14 : 5, height: 5)
            }
        }
        .animation(.easeOut(duration: 0.15), value: card)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func load() async {
        let screenshots = library.oldScreenshots()
        let album = library.userAlbums.max { $0.count < $1.count }.flatMap { $0.count >= Self.minAlbumItems ? $0 : nil }
        var albumItems: [MediaItem] = []
        if let album { albumItems = await library.loadItems(in: album) }
        guard !Task.isCancelled else { return }
        // Show what is known at once, and again when the sizes are read.
        suggestions = make(screenshots: screenshots, album: album, albumItems: albumItems)
        await library.sizes.load(screenshots + albumItems)
        guard !Task.isCancelled else { return }
        suggestions = make(screenshots: screenshots, album: album, albumItems: albumItems)
    }

    private func make(screenshots: [MediaItem], album: MediaAlbum?, albumItems: [MediaItem]) -> [CleanupSuggestion] {
        func size(_ items: [MediaItem]) -> Int64 { items.reduce(0) { $0 + (library.sizes.bytes(of: $1) ?? 0) } }
        func count(_ number: Int, _ one: String, _ many: String) -> String { "\(number.formatted()) \(number == 1 ? one : many)" }
        func meta(_ text: String, _ bytes: Int64) -> String { bytes > 0 ? "\(text) · \(Formatting.storageSize(bytes))" : text }
        /// Items that are still in the library and not in Trash.
        func live(_ ids: [String]) -> [MediaItem] { ids.compactMap { library.isTrashed($0) ? nil : library.itemsByID[$0] } }

        var result: [CleanupSuggestion] = []
        func add(_ id: String, _ title: String, _ text: String, bytes: Int64, showsSize: Bool = true, _ items: [MediaItem], _ route: HomeRoute) {
            result.append(CleanupSuggestion(id: id, title: title, meta: showsSize ? meta(text, bytes) : text, bytes: bytes,
                                            previews: Array(items.prefix(3)), route: route))
        }

        if !screenshots.isEmpty {
            add("screenshots", "Screenshots to clear", count(screenshots.count, "old screenshot", "old screenshots"),
                bytes: size(screenshots), screenshots, .oldScreenshots)
        }
        if let album, !albumItems.isEmpty {
            add("album", album.title, count(albumItems.count, "item", "items"), bytes: size(albumItems), albumItems, .album(album.id))
        }
        if let findings = review.findings {
            let copies = findings.copies.map(live).filter { $0.count > 1 }
            if !copies.isEmpty {
                let extra = copies.flatMap { $0.dropFirst() }
                add("copies", "Exact copies", count(extra.count, "extra copy", "extra copies"), bytes: size(extra),
                    copies.flatMap { $0 }, .review(.copies))
            }
            let large = live(findings.large)
            if !large.isEmpty {
                add("large", "Large files", count(large.count, "item", "items"), bytes: size(large), large, .review(.large))
            }
            let similar = findings.similar.map(live).filter { $0.count > 1 }
            if !similar.isEmpty {
                add("similar", "Similar shots", count(similar.count, "group", "groups"), bytes: size(similar.flatMap { $0.dropFirst() }),
                    showsSize: false, similar.flatMap { $0 }, .review(.similar))
            }
            let blurry = live(findings.blurry)
            if !blurry.isEmpty {
                add("blurry", "Possibly blurry", count(blurry.count, "photo", "photos"), bytes: size(blurry),
                    showsSize: false, blurry, .review(.blurry))
            }
        }
        return result.sorted { $0.bytes > $1.bytes }
    }
}

private struct CleanupCard: View {
    let suggestion: CleanupSuggestion
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                HStack(spacing: -14) {
                    ForEach(suggestion.previews) { item in
                        AssetImage(asset: item.asset, pointSize: CGSize(width: 40, height: 56))
                            .frame(width: 34, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.panel, lineWidth: 2) }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.title).scaledFont(15, weight: .heavy)
                    Text(suggestion.meta).scaledFont(12).foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Text("Review")
                    .scaledFont(12, weight: .bold)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(Palette.panelRaised, in: Capsule())
            }
            .foregroundStyle(Palette.softWhite)
            .padding(12)
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
