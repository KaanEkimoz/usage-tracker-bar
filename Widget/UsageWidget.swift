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
            DashboardWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("AI Abonelikleri")
        .description("Kalan kullanım hakları ve aylık toplam maliyet.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct DashboardWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DashboardEntry

    var snap: DashboardSnapshot { entry.snapshot }

    var body: some View {
        if snap.rows.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.50percent").font(.title2)
                Text("Usage Tracker'ı açın").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            switch family {
            case .systemSmall: small
            case .systemLarge: list(limit: 7, showRenewal: true)
            default: list(limit: 4, showRenewal: false)
            }
        }
    }

    private var total: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Aylık toplam").font(.caption2).foregroundStyle(.secondary)
            Text(Fmt.tryAmount(snap.totalMonthlyTRY))
                .font(.system(size: family == .systemSmall ? 22 : 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            total
            Spacer(minLength: 0)
            // Tightest three tools.
            ForEach(snap.rows.filter { $0.usage?.primaryUsedPercent != nil }
                .sorted { ($0.usage?.primaryUsedPercent ?? 0) > ($1.usage?.primaryUsedPercent ?? 0) }
                .prefix(3)) { row in
                MiniRow(row: row)
            }
            if let next = snap.nextRenewal, let date = next.renewal {
                Text("\(next.tool.shortName) · \(Fmt.renewalPhrase(date))")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func list(limit: Int, showRenewal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom) {
                total
                Spacer()
                if let next = snap.nextRenewal, let date = next.renewal {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Sıradaki yenileme").font(.caption2).foregroundStyle(.secondary)
                        Text("\(next.tool.shortName) · \(Fmt.renewalPhrase(date))").font(.caption.weight(.medium))
                    }
                }
            }
            Divider()
            ForEach(snap.rows.prefix(limit)) { row in
                WideRow(row: row, showRenewal: showRenewal)
            }
            Spacer(minLength: 0)
        }
    }
}

struct MiniRow: View {
    let row: DashboardSnapshot.Row
    var body: some View {
        let used = row.usage?.primaryUsedPercent ?? 0
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(row.tool.shortName).font(.system(size: 10, weight: .medium)).lineLimit(1)
                Spacer()
                Text(Fmt.percent(100 - used)).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
            }
            WidgetBar(used: used)
        }
    }
}

struct WideRow: View {
    let row: DashboardSnapshot.Row
    let showRenewal: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: row.tool.symbol)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(row.tool.shortName).font(.caption.weight(.semibold)).lineLimit(1)
                    if !row.plan.isEmpty {
                        Text(row.plan).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(detail).font(.caption2).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                }
                if let used = row.usage?.primaryUsedPercent {
                    WidgetBar(used: used)
                } else {
                    Text("veri yok").font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var detail: String {
        var parts: [String] = []
        if let used = row.usage?.primaryUsedPercent { parts.append("\(Fmt.percent(100 - used)) kaldı") }
        else if let c = row.usage?.credits { parts.append("\(Int(c.remaining)) \(c.unit)") }
        if let reset = row.usage?.primaryReset, reset > .now { parts.append(Fmt.countdown(to: reset)) }
        if showRenewal, let renewal = row.renewal { parts.append("yenileme \(Fmt.shortDate(renewal))") }
        return parts.joined(separator: " · ")
    }
}

struct WidgetBar: View {
    let used: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(UsageColor.forUsed(used))
                    .frame(width: geo.size.width * min(1, max(0, (100 - used) / 100)))
            }
        }
        .frame(height: 4)
    }
}

extension DashboardSnapshot {
    static var preview: DashboardSnapshot {
        let now = Date.now
        func row(_ t: ToolID, _ plan: String, _ tl: Double, _ used: Double, days: Int) -> Row {
            Row(tool: t, plan: plan, monthlyCostTRY: tl, price: tl, currency: .TRY, period: .monthly,
                renewal: now.addingTimeInterval(Double(days) * 86400),
                usage: ToolUsage(windows: [UsageWindow(label: "5 saat", usedPercent: used, resetsAt: now.addingTimeInterval(7200))]))
        }
        return DashboardSnapshot(rows: [
            row(.claude, "Max 5x", 3600, 42, days: 6), row(.codex, "Plus", 720, 18, days: 12),
            row(.gemini, "AI Pro", 650, 5, days: 20), row(.elevenlabs, "Creator", 800, 63, days: 3),
        ], totalMonthlyTRY: 5770, usdTry: 36, generatedAt: now)
    }
}
