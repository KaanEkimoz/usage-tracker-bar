import SwiftUI
import WidgetKit

struct DashboardEntry: TimelineEntry {
    let date: Date
    let snapshot: DashboardSnapshot
}

struct DashboardProvider: TimelineProvider {
    func placeholder(in context: Context) -> DashboardEntry {
        DashboardEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (DashboardEntry) -> Void) {
        let snap = SharedStore.read() ?? (context.isPreview ? .preview : .empty)
        completion(DashboardEntry(date: .now, snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DashboardEntry>) -> Void) {
        let snap = SharedStore.read() ?? .empty
        // The app reloads timelines after every refresh; this is only a fallback.
        completion(Timeline(entries: [DashboardEntry(date: .now, snapshot: snap)],
                            policy: .after(.now.addingTimeInterval(15 * 60))))
    }
}

@main
struct UsageTrackerWidgetBundle: WidgetBundle {
    var body: some Widget { UsageTrackerWidget() }
}

struct UsageTrackerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "UsageTrackerWidget", provider: DashboardProvider()) { entry in
            DashboardWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("AI Subscriptions")
        .description("How much of each tool you've used, and your monthly total.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct DashboardWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DashboardEntry
    var body: some View { DashboardWidgetView(snap: entry.snapshot, family: family) }
}
