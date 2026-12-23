import SwiftUI

/// How many photos, videos and screenshots were taken each week. Swipe or tap ‹ for earlier weeks,
/// tap a day to open it. Android equivalent: `RollStatsCard`.
struct RollStatsCard: View {
    private static let weeks = 104

    let perDay: [Date: RollCount]
    let onOpenDay: (Date) -> Void

    @State private var weeksAgo: Int? = 0

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach((0..<Self.weeks).reversed(), id: \.self) { ago in
                    WeekPanel(week: RollWeek(weeksAgo: ago, perDay: perDay), canGoForward: ago > 0,
                              onMove: { show(ago + $0) }, onOpenDay: onOpenDay)
                        .padding(.horizontal, 14)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $weeksAgo)
        .defaultScrollAnchor(.trailing)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Palette.panel)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        // Without this, the row would take all the height it can get.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func show(_ ago: Int) {
        withAnimation { weeksAgo = min(max(ago, 0), Self.weeks - 1) }
    }
}

private struct WeekPanel: View {
    let week: RollWeek
    let canGoForward: Bool
    /// 1 for the week before, -1 for the week after.
    let onMove: (Int) -> Void
    let onOpenDay: (Date) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(week.label).scaledFont(11, weight: .heavy).kerning(0.4).foregroundStyle(Palette.muted)
                Spacer()
                arrow("chevron.left", label: "Earlier week", isEnabled: true) { onMove(1) }
                arrow("chevron.right", label: "Later week", isEnabled: canGoForward) { onMove(-1) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(week.total.total.formatted()).scaledFont(24, weight: .black).kerning(-0.8)
                Text("moments captured").scaledFont(12).foregroundStyle(Palette.muted)
                Spacer()
                if let change = week.change { Text(change).scaledFont(12, weight: .bold) }
            }
            .padding(.bottom, 6)

            let peak = max(week.counts.map(\.total).max() ?? 0, 1)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(week.days.indices, id: \.self) { index in
                    DayBar(day: week.days[index], count: week.counts[index], peak: peak) { onOpenDay(week.days[index]) }
                }
            }
            .padding(.bottom, 8)

            HStack {
                legend("Photos", Palette.lime, week.total.photos)
                Spacer()
                legend("Videos", Palette.statsVideo, week.total.videos)
                Spacer()
                legend("Screenshots", Palette.statsScreenshot, week.total.screenshots)
            }
        }
        .foregroundStyle(Palette.softWhite)
    }

    private func arrow(_ icon: String, label: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .scaledFont(12, weight: .semibold)
                .foregroundStyle(isEnabled ? Palette.muted : Palette.panelRaised)
                .frame(width: 34, height: 28)
                .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    private func legend(_ name: String, _ color: Color, _ count: Int) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 7, height: 7)
            Text(name).foregroundStyle(Palette.muted)
            Text(count.formatted()).fontWeight(.bold)
        }
        .scaledFont(11)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct DayBar: View {
    private static let height: CGFloat = 52
    /// Days whose bar has already grown, so it doesn't replay while scrolling.
    @MainActor private static var grown: Set<Date> = []

    let day: Date
    let count: RollCount
    let peak: Int
    let onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isGrown = false

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        let isFuture = day > Date()
        Button(action: onOpen) {
            VStack(spacing: 0) {
                Text(isFuture ? " " : count.total.formatted())
                    .scaledFont(11, weight: isToday ? .heavy : .semibold)
                    .foregroundStyle(isToday ? Palette.softWhite : Palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.bottom, 3)
                bar.frame(width: 16, height: Self.height, alignment: .bottom)
                Text(day.formatted(.dateTime.weekday(.narrow)))
                    .scaledFont(10, weight: isToday ? .bold : .regular)
                    .foregroundStyle(isToday ? Palette.softWhite : Palette.muted)
                    .opacity(isFuture ? 0.5 : 1)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(count.total == 0)
        .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(count.total) taken")
        .onAppear {
            guard !isGrown else { return }
            withAnimation(reduceMotion || Self.grown.contains(day) ? nil : .spring(response: 0.6, dampingFraction: 0.6)) { isGrown = true }
            Self.grown.insert(day)
        }
    }

    @ViewBuilder
    private var bar: some View {
        if count.total == 0 {
            RoundedRectangle(cornerRadius: 2).fill(Palette.panelRaised).frame(height: 3)
        } else {
            VStack(spacing: 0) {
                part(count.photos, Palette.lime)
                part(count.videos, Palette.statsVideo)
                part(count.screenshots, Palette.statsScreenshot)
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 4))
            .scaleEffect(y: isGrown ? 1 : 0, anchor: .bottom)
        }
    }

    private func part(_ number: Int, _ color: Color) -> some View {
        color.frame(height: Self.height * CGFloat(number) / CGFloat(peak))
    }
}
