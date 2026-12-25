import SwiftUI
import WidgetKit

@main
struct MyRollWidgetBundle: WidgetBundle {
    var body: some Widget {
        MemoryWidget()
        TodayWidget()
        OnThisDayWidget()
    }
}

/// One photo from this day, full size, with a short caption. Changes once a day.
struct MemoryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "memory", provider: DayProvider(sample: MemoryContent.sample, load: WidgetReader.memory(on:))) { entry in
            MemoryWidgetView(content: entry.content).widgetPanel()
        }
        .configurationDisplayName("Memory")
        .description("A memory from this day")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

/// How many photos and videos were taken today, and a pill that opens them in Sort.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        // iOS allows about 40 to 70 updates a day, so new photos are counted every half hour.
        let provider = DayProvider(sample: TodayContent.sample, interval: 30 * 60, load: WidgetReader.today(on:))
        return StaticConfiguration(kind: "today", provider: provider) { entry in
            TodayWidgetView(content: entry.content).widgetPanel()
        }
        .configurationDisplayName("Today")
        .description("Today's new photos")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

/// Up to three past years side by side.
struct OnThisDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "onthisday", provider: DayProvider(sample: OnThisDayContent.sample, load: WidgetReader.onThisDay(on:))) { entry in
            OnThisDayWidgetView(content: entry.content).widgetPanel()
        }
        .configurationDisplayName("On this day")
        .description("Photos from this day over the years")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct DayEntry<Content>: TimelineEntry {
    let date: Date
    /// Nil when there is nothing to show yet.
    let content: Content?
}

/// Prepares today and tomorrow, so the widget changes at midnight even when iOS updates it late.
/// MyRoll also asks for an update whenever it closes or something changes.
struct DayProvider<Content>: TimelineProvider {
    let sample: Content
    /// How often to look for new photos during the day. Nil when the content changes only once a day.
    let interval: TimeInterval?
    let load: (Date) async -> Content?

    init(sample: Content, interval: TimeInterval? = nil, load: @escaping (Date) async -> Content?) {
        self.sample = sample
        self.interval = interval
        self.load = load
    }

    func placeholder(in context: Context) -> DayEntry<Content> { DayEntry(date: Date(), content: sample) }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry<Content>) -> Void) {
        let isPreview = context.isPreview
        Task {
            let content = await load(Date())
            // The list of widgets shows a drawn sample when there is no real photo to show.
            completion(DayEntry(date: Date(), content: content ?? (isPreview ? sample : nil)))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry<Content>>) -> Void) {
        Task {
            let now = Date()
            let calendar = Calendar.current
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(24 * 60 * 60)
            let entries = [
                DayEntry(date: now, content: await load(now)),
                DayEntry(date: tomorrow, content: await load(tomorrow)),
            ]
            // Five past midnight, like Android.
            let next = min(tomorrow.addingTimeInterval(5 * 60), interval.map { now.addingTimeInterval($0) } ?? .distantFuture)
            completion(Timeline(entries: entries, policy: .after(next)))
        }
    }
}
