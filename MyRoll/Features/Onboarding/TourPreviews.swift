import SwiftUI

// Pictures of the five tabs for the tour, with sample photos and sample numbers. Android equivalent: the
// previews in `OnboardingTour.kt`. Names differ where the iPhone app's own screens do.

/// Where each preview starts, under the bars.
private let topGap: CGFloat = 48

private struct PreviewTitle: View {
    let text: String

    var body: some View {
        Text(text).scaledFont(26, weight: .black).kerning(-0.8).foregroundStyle(Palette.softWhite)
    }
}

// MARK: - Home

struct HomePreview: View {
    private struct Story: Identifiable {
        let label: String
        let photo: SampleImage
        let isNew: Bool
        var id: String { label }
    }

    private static let stories = [
        Story(label: "Surprise me", photo: .kitten, isNew: true), Story(label: "Continue", photo: .koi, isNew: true),
        Story(label: "Memory", photo: .lakeTrail, isNew: true), Story(label: "Favorites", photo: .candles, isNew: false),
        Story(label: "Today", photo: .puppy, isNew: false),
    ]

    @Environment(\.onboardingFrame) private var frame

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            HStack(alignment: .top, spacing: 14) {
                ForEach(Self.stories.indices, id: \.self) { index in
                    story(Self.stories[index]).pop(delay: Double(index) * 0.06)
                }
            }
            .padding(.leading, 16)
            .padding(.bottom, 18)
            // Wider than the screen, like the row in the app.
            .frame(width: frame.width, alignment: .leading)
            continueCard.rise(delay: 0.15, seconds: 0.5).padding(.horizontal, 16).padding(.bottom, 16)
            memory.rise(delay: 0.25, seconds: 0.5).padding(.horizontal, 16)
        }
        .foregroundStyle(Palette.softWhite)
        .padding(.top, frame.top + topGap - 8)
        .padding(.bottom, frame.bottom + 132)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image("MyRollLogo").resizable().scaledToFit().frame(width: 34, height: 30)
            Text("myroll").scaledFont(22, weight: .black).kerning(-0.8)
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .frame(width: 44, height: 44)
                .background(Palette.panel, in: Circle())
            SamplePhoto(photo: .retriever, width: 160)
                .frame(width: 44, height: 44)
                .clipShape(Circle())
                .overlay { Circle().strokeBorder(Palette.lime, lineWidth: 2) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private func story(_ story: Story) -> some View {
        VStack(spacing: 6) {
            SamplePhoto(photo: story.photo, width: 200)
                .clipShape(Circle())
                .padding(5)
                .overlay { Circle().strokeBorder(story.isNew ? Palette.lime : Palette.panelRaised, lineWidth: 2.5) }
                .frame(width: 66, height: 66)
            Text(story.label).scaledFont(11).foregroundStyle(Palette.muted).lineLimit(1).fixedSize()
        }
        .frame(width: 66)
    }

    private var continueCard: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .topLeading) {
                SamplePhoto(photo: .peak, width: 180)
                    .frame(width: 58, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .rotationEffect(.degrees(6))
                    .offset(x: 10)
                SamplePhoto(photo: .kitten, width: 180)
                    .frame(width: 60, height: 82)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.panel, lineWidth: 2) }
                    .offset(y: 6)
            }
            .frame(width: 70, height: 88, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 0) {
                Text("KEEP SCROLLING").scaledFont(12, weight: .heavy).kerning(0.4).foregroundStyle(Palette.lime)
                Text("All · 1,240 left").scaledFont(16, weight: .bold).padding(.top, 3)
                GeometryReader { geo in
                    Capsule().fill(Palette.panelRaised)
                        .overlay(alignment: .leading) { Capsule().fill(Palette.lime).frame(width: geo.size.width * 0.62) }
                }
                .frame(height: 6)
                .padding(.top, 9)
                Text("62% sorted").scaledFont(12).foregroundStyle(Palette.muted).padding(.top, 6)
            }
            .lineLimit(1)
            Image(systemName: "play.fill")
                .font(.system(size: 18))
                .foregroundStyle(Palette.onLime)
                .frame(width: 50, height: 50)
                .background(Palette.lime, in: Circle())
        }
        .padding(14)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private var memory: some View {
        SamplePhoto(photo: .koi, width: 720)
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: Palette.ink.opacity(0.92), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .top) {
                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { bar in
                        Capsule().fill(Palette.softWhite.opacity(bar == 0 ? 1 : 0.35)).frame(height: 3)
                    }
                }
                .padding(14)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("ON THIS DAY")
                        .scaledFont(11, weight: .heavy)
                        .kerning(0.5)
                        .foregroundStyle(Palette.onLime)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Palette.lime, in: RoundedRectangle(cornerRadius: 8))
                    Text("1 year ago").scaledFont(26, weight: .heavy).kerning(-0.5).padding(.top, 10).padding(.bottom, 2)
                    Text("8 Dec 2025 · 14 photos, 2 videos").scaledFont(14).foregroundStyle(Palette.muted)
                }
                .lineLimit(1)
                .padding(18)
            }
            .frame(maxHeight: 380)
            .clipShape(RoundedRectangle(cornerRadius: 26))
    }
}

// MARK: - Search

struct SearchPreview: View {
    private static let results: [SampleImage] = [
        .peak, .kitten, .candles, .leafKitten, .koi, .puppy, .lakeTrail, .catPuddle, .lakeSit, .waffles, .catBench, .deer,
    ]

    @Environment(\.onboardingFrame) private var frame
    @Environment(\.staysStill) private var staysStill
    @State private var typed = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PreviewTitle(text: "Search").padding(.horizontal, 16)
            HStack(spacing: 0) {
                Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(Palette.muted).padding(.trailing, 10)
                Text(String("camera".prefix(staysStill ? 6 : typed))).scaledFont(17, weight: .bold)
                Loop { time in
                    Palette.lime.frame(width: 2, height: 20).opacity(Motion.loop(time, every: 0.8) < 0.5 ? 1 : 0)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .background(Palette.panel, in: Capsule())
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
            HStack(spacing: 8) {
                ForEach(["All", "Photos", "Videos", "Favorites"], id: \.self) { chip in
                    Text(chip)
                        .scaledFont(13, weight: .bold)
                        .foregroundStyle(chip == "All" ? Palette.onLime : Palette.softWhite)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(chip == "All" ? Palette.lime : Palette.panel, in: Capsule())
                }
            }
            .padding(.leading, 16)
            .padding(.bottom, 14)
            Text("18 results").scaledFont(13).foregroundStyle(Palette.muted).padding(.leading, 16).padding(.bottom, 10)
            VStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { column in
                            SamplePhoto(photo: Self.results[row * 3 + column], width: 260)
                                .aspectRatio(1, contentMode: .fit)
                                .pop(delay: Double(row * 3 + column + 10) * 0.05, seconds: 0.4)
                        }
                    }
                }
            }
        }
        .foregroundStyle(Palette.softWhite)
        .padding(.top, frame.top + topGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            for count in 1...6 {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled else { return }
                typed = count
            }
        }
    }
}

// MARK: - Sort

struct SortPreview: View {
    private struct Action: Identifiable {
        let label: String
        let icon: String
        var id: String { label }
    }

    private static let actions = [
        Action(label: "Favorite", icon: "heart"), Action(label: "Tag", icon: ProFeature.tags.icon),
        Action(label: "Move", icon: ProFeature.albums.icon), Action(label: "Share", icon: "square.and.arrow.up"),
    ]

    @Environment(\.onboardingFrame) private var frame

    var body: some View {
        SamplePhoto(photo: .puppy, width: 1080)
            .overlay {
                LinearGradient(stops: [
                    .init(color: Palette.ink.opacity(0.45), location: 0), .init(color: .clear, location: 0.2),
                    .init(color: .clear, location: 0.6), .init(color: Palette.ink.opacity(0.6), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .topLeading) {
                Text("All · 1,240 left")
                    .scaledFont(13, weight: .bold)
                    .padding(.leading, 16)
                    .padding(.top, frame.top + topGap - 4)
            }
            .overlay(alignment: .bottomTrailing) {
                VStack(spacing: 9) {
                    ForEach(Self.actions.indices, id: \.self) { index in
                        VStack(spacing: 0) {
                            Image(systemName: Self.actions[index].icon).font(.system(size: 22)).frame(width: 48, height: 48)
                            Text(Self.actions[index].label).scaledFont(11, weight: .semibold)
                        }
                        .rise(delay: Double(index) * 0.07, seconds: 0.4)
                    }
                }
                .padding(.trailing, 10)
                .padding(.bottom, frame.bottom + 140)
            }
            .overlay(alignment: .bottomLeading) {
                Text("Swipe up for next · left to trash")
                    .scaledFont(14, weight: .semibold)
                    .padding(.leading, 16)
                    .padding(.trailing, 80)
                    .padding(.bottom, frame.bottom + 128)
            }
            .foregroundStyle(Palette.softWhite)
            .shadow(color: .black.opacity(0.7), radius: 4, y: 1)
    }
}

// MARK: - Albums

struct AlbumsPreview: View {
    private struct Album {
        let name: String
        let cover: SampleImage
        let count: String
    }

    private static let albums = [
        Album(name: "Recents", cover: .kitten, count: "8,214"), Album(name: "Screenshots", cover: .leafKitten, count: "1,903"),
        Album(name: "Family", cover: .puppy, count: "2,640"), Album(name: "Trips", cover: .peak, count: "412"),
        Album(name: "Pets", cover: .catPuddle, count: "238"), Album(name: "Birthdays", cover: .birthdayGirl, count: "96"),
    ]

    @Environment(\.onboardingFrame) private var frame

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                PreviewTitle(text: "Albums")
                Spacer()
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(Palette.panel, in: Circle())
            }
            .padding(.bottom, 16)
            VStack(spacing: 14) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: 10) {
                        tile(row * 2)
                        tile(row * 2 + 1)
                    }
                }
            }
        }
        .foregroundStyle(Palette.softWhite)
        .padding(.horizontal, 16)
        .padding(.top, frame.top + topGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func tile(_ index: Int) -> some View {
        let album = Self.albums[index]
        return VStack(alignment: .leading, spacing: 0) {
            SamplePhoto(photo: album.cover, width: 400).frame(height: 150).clipShape(RoundedRectangle(cornerRadius: 18))
            Text(album.name).scaledFont(14, weight: .bold).padding(.top, 7)
            Text(album.count).scaledFont(12).foregroundStyle(Palette.muted)
        }
        .rise(delay: Double(index) * 0.06)
    }
}

// MARK: - You

struct YouPreview: View {
    private struct Number {
        let value: String
        let label: String
        init(_ value: String, _ label: String) { self.value = value; self.label = label }
    }

    private static let totals = [Number("12.4k", "Photos"), Number("1,032", "Videos"), Number("48", "Albums")]
    private static let week = [Number("320", "Photos"), Number("84", "Videos"), Number("12", "Screenshots")]
    private static let days: [CGFloat] = [18, 30, 12, 40, 26, 34, 8]
    private static let dayNames = ["M", "T", "W", "T", "F", "S", "S"]

    @Environment(\.onboardingFrame) private var frame

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("You").scaledFont(20, weight: .heavy)
                Spacer()
                Image(systemName: "gearshape").font(.system(size: 20))
            }
            .padding(.vertical, 6)
            HStack(spacing: 18) {
                SamplePhoto(photo: .retriever, width: 260)
                    .clipShape(Circle())
                    .padding(5.5)
                    .overlay { Circle().strokeBorder(Palette.lime, lineWidth: 2.5) }
                    .frame(width: 88, height: 88)
                HStack {
                    ForEach(Self.totals, id: \.label) { total in
                        VStack(spacing: 2) {
                            Text(total.value).scaledFont(19, weight: .heavy)
                            Text(total.label).scaledFont(12).foregroundStyle(Palette.muted)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 14)
            .rise()
            Text("128 favorites · 46 tagged").scaledFont(13).foregroundStyle(Palette.muted).padding(.bottom, 14)
            weekCard.rise(delay: 0.1).padding(.bottom, 12)
            storageCard.rise(delay: 0.2)
        }
        .foregroundStyle(Palette.softWhite)
        .padding(.horizontal, 16)
        .padding(.top, frame.top + topGap - 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var weekCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("This week").scaledFont(15, weight: .bold)
            HStack(spacing: 8) {
                ForEach(Self.week, id: \.label) { number in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(number.value).scaledFont(18, weight: .heavy)
                        Text(number.label).scaledFont(12).foregroundStyle(Palette.muted)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Self.days.indices, id: \.self) { day in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(day == 6 ? Palette.panelRaised : Palette.lime)
                            .frame(height: Self.days[day])
                        Text(Self.dayNames[day]).scaledFont(11).foregroundStyle(Palette.muted)
                    }
                }
            }
            .frame(height: 62, alignment: .bottom)
        }
        .padding(16)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 20))
    }

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Storage").scaledFont(15, weight: .bold)
                Spacer()
                Text("38.6 GB").scaledFont(13).foregroundStyle(Palette.muted)
            }
            .padding(.bottom, 10)
            GeometryReader { geo in
                let width = geo.size.width - 4
                HStack(spacing: 2) {
                    Palette.lime.frame(width: width * 0.46)
                    Palette.statsVideo.frame(width: width * 0.41)
                    Palette.panelRaised
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
            Text("Free up 2.4 GB").scaledFont(14, weight: .bold).foregroundStyle(Palette.lime).padding(.top, 12)
        }
        .padding(16)
        .background(Palette.panel, in: RoundedRectangle(cornerRadius: 20))
    }
}
