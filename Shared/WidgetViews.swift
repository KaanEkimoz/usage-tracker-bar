import SwiftUI
import WidgetKit

/// Widget layouts. Lives in Shared so the app can render it for previews/snapshots.
/// Visual language follows the macOS Batteries widget: rings with the item's icon inside.
struct DashboardWidgetView: View {
    let snap: DashboardSnapshot
    let family: WidgetFamily

    var body: some View {
        if let primary = snap.rows.first {
            VStack(alignment: .leading, spacing: 7) {
                PrimaryWeeklyLine(row: primary)
                switch family {
                case .systemSmall: SmallLayout(snap: snap)
                case .systemLarge: LargeLayout(snap: snap)
                default: MediumLayout(snap: snap)
                }
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.50percent")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                Text("Open AI Usage Tracker")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: Pieces

private struct PrimaryWeeklyLine: View {
    let row: DashboardSnapshot.Row

    var body: some View {
        HStack(spacing: 4) {
            ToolTile(tool: row.tool, size: 14)
            Text("\(row.tool.shortName) · Weekly")
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 3)
            if let weekly = row.usage?.weeklyWindow, weekly.resetsAt.map({ $0 > .now }) ?? true {
                Text("\(Fmt.percent(weekly.usedPercent)) used")
                    .monospacedDigit()
                    .foregroundStyle(UsageLevel(used: weekly.usedPercent).textColor)
                    .fixedSize()
            } else {
                Text("No weekly data")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .font(.system(size: 10.5, weight: .semibold))
    }
}

private struct TotalBlock: View {
    let snap: DashboardSnapshot
    var size: CGFloat = 22

    var body: some View {
        let cost = snap.monthlyTotal
        VStack(alignment: .leading, spacing: 0) {
            Text("Monthly total")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Text(verbatim: cost.usd.map { Fmt.price($0, .USD) } ?? "—")
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .tracking(size > 20 ? -0.5 : -0.2)
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if let secondary = Fmt.secondaryPrice(cost) {
                Text(verbatim: secondary)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
            }
        }
    }
}

private struct NextRenewalLine: View {
    let snap: DashboardSnapshot
    var compact = false

    var body: some View {
        if let next = snap.nextRenewal, let date = next.renewal {
            HStack(spacing: 4) {
                ToolTile(tool: next.tool, size: 12)
                Text(compact ? "\(next.tool.shortName) · \(Fmt.renewalShort(date))"
                             : "\(next.tool.shortName) \(Fmt.renewalPhrase(date))")
                    .lineLimit(1)
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(Fmt.daysUntil(date) <= 3 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        }
    }
}

/// Ring + tile + used percent, Batteries-widget style.
private struct ToolRing: View {
    let row: DashboardSnapshot.Row
    var diameter: CGFloat = 40

    var used: Double? { row.usage?.primaryUsedPercent }

    var body: some View {
        VStack(spacing: 4) {
            CapacityRing(used: used, lineWidth: max(3, diameter * 0.09)) {
                ToolTile(tool: row.tool, size: diameter * 0.5)
            }
            .frame(width: diameter, height: diameter)
            Text(used.map(Fmt.percent) ?? "—")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(used.map { UsageLevel(used: $0).textColor } ?? .secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: row.tool.displayName))
        .accessibilityValue(used.map { Text("\(Fmt.percent($0)) used") } ?? Text("No data yet"))
    }
}

/// The small widget prioritizes the tightest remaining tools after the featured one.
private func ringRows(_ snap: DashboardSnapshot) -> [DashboardSnapshot.Row] {
    let otherRows = snap.rows.dropFirst()
    let withUsage = otherRows.filter { $0.usage?.primaryUsedPercent != nil }
        .sorted { ($0.usage?.primaryUsedPercent ?? 0) > ($1.usage?.primaryUsedPercent ?? 0) }
    return withUsage + otherRows.filter { $0.usage?.primaryUsedPercent == nil }
}

// MARK: Layouts

private struct SmallLayout: View {
    let snap: DashboardSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TotalBlock(snap: snap, size: 20)
            Spacer(minLength: 3)
            HStack(spacing: 0) {
                ForEach(ringRows(snap).prefix(2)) { row in
                    ToolRing(row: row, diameter: 34)
                        .frame(maxWidth: .infinity)
                }
            }
            Spacer(minLength: 3)
            NextRenewalLine(snap: snap)
        }
    }
}

private struct MediumLayout: View {
    let snap: DashboardSnapshot

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                TotalBlock(snap: snap, size: 22)
                Text("\(snap.rows.filter { $0.price > 0 }.count) Paid Subscriptions")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text("Next renewal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                NextRenewalLine(snap: snap, compact: true)
            }
            .frame(width: 108, alignment: .leading)

            let rows = Array(snap.rows.dropFirst().prefix(7))
            let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 4)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(rows) { ToolRing(row: $0, diameter: 32) }
            }
            .frame(maxHeight: .infinity, alignment: rows.count > 4 ? .top : .center)
        }
    }
}

private struct LargeLayout: View {
    let snap: DashboardSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .lastTextBaseline) {
                TotalBlock(snap: snap, size: 26)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Next renewal")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    NextRenewalLine(snap: snap)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(snap.rows.dropFirst().prefix(6).enumerated()), id: \.element.id) { index, row in
                    LargeRow(row: row)
                    if index < min(snap.rows.count, 7) - 1 {
                        Divider().padding(.leading, 34).opacity(0.6)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private struct LargeRow: View {
    let row: DashboardSnapshot.Row

    var body: some View {
        let used = row.usage?.primaryUsedPercent
        HStack(spacing: 10) {
            ToolTile(tool: row.tool, size: 24)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(row.tool.shortName)
                        .font(.system(size: 12, weight: .semibold))
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(used.map(Fmt.percent) ?? "—")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(used.map { UsageLevel(used: $0).textColor } ?? .secondary)
                }
                CapacityBar(used: used ?? 0, height: 3)
                    .opacity(used == nil ? 0.35 : 1)
            }
        }
        .padding(.vertical, 6)
    }

    private var detail: String {
        var parts: [String] = []
        if !row.plan.isEmpty { parts.append(row.plan) }
        if (row.usage?.windows.count ?? 0) > 1, let label = row.usage?.primaryWindowLabel { parts.append(label) }
        if let reset = row.usage?.primaryReset, reset > .now { parts.append("↻ \(Fmt.resetClock(reset))") }
        if let renewal = row.renewal { parts.append(Fmt.shortDate(renewal)) }
        return parts.joined(separator: " · ")
    }
}

extension DashboardSnapshot {
    /// Gallery / design preview data.
    static var preview: DashboardSnapshot {
        let now = Date.now
        func row(_ t: ToolID, _ plan: String, _ tl: Double, _ used: Double?, days: Int) -> Row {
            Row(tool: t, plan: plan, price: tl, currency: .TRY, period: .monthly,
                renewal: now.addingTimeInterval(Double(days) * 86400),
                usage: used.map { ToolUsage(windows: [UsageWindow(label: WindowLabel.fiveHour, usedPercent: $0,
                                                                   resetsAt: now.addingTimeInterval(5400))]) })
        }
        var snapshot = DashboardSnapshot(rows: [
            row(.claude, "Max", 5070, 77, days: 6), row(.codex, "Plus", 1014, 12, days: 12),
            row(.gemini, "AI Pro", 720, nil, days: 20), row(.antigravity, "Google AI Pro", 0, 0, days: 20),
            row(.grok, "SuperGrok", 1520, 93, days: 2), row(.elevenlabs, "Creator", 1115, 41, days: 15),
            row(.higgsfield, "Pro", 1470, 55, days: 25),
        ], exchangeRates: ExchangeRates(perUSD: ["TRY": 50.7]), generatedAt: now)
        snapshot.rows[0].usage?.windows.append(
            UsageWindow(label: WindowLabel.weekly, usedPercent: 31,
                        resetsAt: now.addingTimeInterval(3 * 86400), isWeekly: true)
        )
        return snapshot
    }
}
