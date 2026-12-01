import SwiftUI

/// Home tab: greeting, continue sorting, recent media, weekly activity and library stats.
/// Android equivalent: `HomeTabContent`.
struct HomeView: View {
    @Environment(PhotoLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @AppStorage("profileName") private var profileName = ""
    @State private var viewer: ViewerRequest?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(Formatting.greeting(hour: Calendar.current.component(.hour, from: Date()), name: profileName))
                        .font(.system(size: 26, weight: .semibold))
                        .padding(.top, 8)

                    continueCard
                    recentSection
                    WeeklyActivityCard(dates: library.items.prefix(5000).compactMap(\.date))
                    statsCard
                }
                .padding(16)
            }
            .background(Palette.ink)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkle").foregroundStyle(Palette.lime)
                        Text("MyRoll").font(.system(size: 17, weight: .semibold))
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .mediaViewer($viewer)
        }
    }

    private var continueCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Continue sorting")
            Text("\(library.items.count) photos and videos")
                .font(.system(size: 20, weight: .semibold))
            Text("Pick up where you left off. Swipe left to Trash, heart to favorite, Move to file into albums.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.muted)
            Button("Continue sorting") { router.continueSorting() }
                .buttonStyle(LimeButtonStyle())
                .disabled(library.items.isEmpty)
        }
        .card()
    }

    @ViewBuilder
    private var recentSection: some View {
        let recent = Array(library.items.prefix(12))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Recent")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(recent) { item in
                            MediaThumbnail(item: item)
                                .frame(width: 96, height: 96)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .onTapGesture {
                                    viewer = ViewerRequest(items: recent, startID: item.id)
                                }
                        }
                    }
                }
            }
        }
    }

    private var statsCard: some View {
        let photos = library.items.filter { !$0.isVideo }.count
        let videos = library.items.count - photos
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Your library")
            HStack {
                StatTile(value: "\(photos)", label: "Photos")
                StatTile(value: "\(videos)", label: "Videos")
                StatTile(value: "\(library.favorites.count)", label: "Favorites")
                StatTile(value: "\(library.userAlbums.count)", label: "Albums")
            }
        }
        .card()
    }
}

struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 11)).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Bar chart of items captured each day this week. Android equivalent: `WeeklyGalleryActivity`.
private struct WeeklyActivityCard: View {
    let dates: [Date]

    var body: some View {
        let calendar = Calendar.current
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        let days = Timeline.dailyCounts(dates: dates, weekStart: weekStart, calendar: calendar)
        let maxCount = max(days.map(\.count).max() ?? 0, 1)
        let total = days.reduce(0) { $0 + $1.count }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "This week")
                Spacer()
                Text("\(total) new").font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(days) { day in
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(day.count > 0 ? Palette.lime : Palette.panelRaised)
                            .frame(height: max(6, 70 * CGFloat(day.count) / CGFloat(maxCount)))
                        Text(day.date.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 92, alignment: .bottom)
        }
        .card()
    }
}
