import AppKit
import SwiftUI

/// Menu bar panel. Answers two questions at a glance:
/// how much is left in each tool, and what all of it costs per month.
struct MenuPanel: View {
    @Environment(AppState.self) private var state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var openSettings: (ToolID?) -> Void = { SettingsWindowController.shared.show(focus: $0) }

    var body: some View {
        VStack(spacing: 0) {
            if state.showWeeklySummary, let tool = state.enabledTools.first {
                HStack(spacing: 8) {
                    ToolTile(tool: tool, size: 18)
                    Text("\(tool.displayName) · Weekly")
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if state.binding(tool).usageMode == .automatic,
                       let window = state.usage[tool]?.weeklyWindow,
                       (window.resetsAt ?? .distantFuture) > .now {
                        Text("\(Fmt.percent(min(100, max(0, window.usedPercent)))) used")
                            .monospacedDigit()
                    } else {
                        Text("No weekly data")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 12)

            ScrollView {
                if state.enabledTools.isEmpty {
                    emptyState
                } else {
                    ToolGroup(tools: state.enabledTools, openSettings: openSettings)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 10)
                }
            }
            .frame(maxHeight: 560)
            .fixedSize(horizontal: false, vertical: true)

            Divider()
            footer
        }
        .frame(width: 380)
    }

    // MARK: Header

    private var header: some View {
        let cost = state.monthlyTotal
        return VStack(alignment: .leading, spacing: 1) {
            Text("Monthly total")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: cost.usd.map { Fmt.price($0, .USD) } ?? "—")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .tracking(-0.6)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: cost.usd ?? 0))
                    .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: cost.usd)
                if let secondary = Fmt.secondaryPrice(cost) {
                    Text(verbatim: secondary)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            if cost.usd == nil {
                Text("Exchange rate unavailable")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text(verbatim: subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var subtitle: String {
        let paid = state.enabledTools.filter { state.binding($0).price > 0 }.count
        return String(localized: "\(paid) Paid Subscriptions")
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.slash")
                .font(.system(size: 24))
                .foregroundStyle(.tertiary)
            Text("No tools tracked")
                .font(.system(size: 13, weight: .semibold))
            Button("Choose Tools…") { openSettings(nil) }
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            RefreshButton()
            Spacer()
            Button {
                openSettings(nil)
            } label: {
                Label("Settings…", systemImage: "gearshape")
            }
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }
}

private struct RefreshButton: View {
    @Environment(AppState.self) private var state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let busy = state.isRefreshingAll || !state.refreshing.isEmpty
        Button {
            Task { await state.refreshAll() }
        } label: {
            HStack(spacing: 5) {
                Group {
                    if busy && !reduceMotion {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
                Group {
                    if busy {
                        Text("Refreshing…")
                    } else if let last = state.lastRefresh {
                        Text("Updated \(Fmt.relative(last))")
                    } else {
                        Text("Refresh")
                    }
                }
                .foregroundStyle(.secondary)
            }
        }
        .disabled(busy)
        .accessibilityLabel(Text(busy ? "Refreshing…" : "Refresh"))
        .accessibilityValue(state.lastRefresh.map { Text("Updated \(Fmt.relative($0))") } ?? Text(""))
        .help(Text("Refresh all (⌘R)"))
        .keyboardShortcut("r", modifiers: .command)
    }
}

// MARK: Grouped list

/// One inset-grouped container, like a System Settings section.
private struct ToolGroup: View {
    let tools: [ToolID]
    let openSettings: (ToolID?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(tools.enumerated()), id: \.element) { index, tool in
                ToolRow(tool: tool, openSettings: openSettings)
                if index < tools.count - 1 {
                    Divider().padding(.leading, 52)
                }
            }
        }
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ToolRow: View {
    @Environment(AppState.self) private var state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tool: ToolID
    let openSettings: (ToolID?) -> Void

    var body: some View {
        let sub = state.binding(tool)
        let usage = state.displayUsage(tool)
        let windows = Array(usage?.windows.prefix(tool == .antigravity ? 4 : 3) ?? [])
        let headline = headlineUsed(usage)
        // Name the limit the big number belongs to, so "%12" can't be misread.
        let headlineLabel = windows.count > 1
            ? usage?.primaryWindowLabel.map { String(localized: "\($0) · used") } ?? String(localized: "used")
            : String(localized: "used")

        HStack(alignment: .top, spacing: 12) {
            ToolTile(tool: tool, size: 28)

            VStack(alignment: .leading, spacing: 7) {
                // Title line: name + plan, headline used % (tightest limit) on the right.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tool.displayName)
                            .font(.system(size: 13, weight: .semibold))
                        Text(sub.plan.isEmpty ? String(localized: "No plan set") : sub.plan)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if sub.price > 0 {
                            let cost = state.effectiveRates.cost(for: sub.billingAmount, secondary: state.secondaryCurrency)
                            Text(verbatim: Fmt.costLine(cost, fallback: sub.billingAmount, period: sub.period))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    Spacer(minLength: 8)
                    if let headline {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(Fmt.percent(headline))
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(UsageLevel(used: headline).textColor)
                                .contentTransition(reduceMotion ? .identity : .numericText(value: headline))
                                .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: headline)
                            Text(verbatim: headlineLabel)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.trailing)
                        }
                    } else if state.refreshing.contains(tool) {
                        ProgressView().controlSize(.small)
                    } else {
                        statusAction(usage)
                    }
                }

                if windows.count > 0 {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(windows.enumerated()), id: \.element.id) { index, window in
                            if let group = window.group, index == 0 || windows[index - 1].group != group {
                                Text(verbatim: group)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.top, index == 0 ? 0 : 3)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            WindowLine(window: window)
                        }
                    }
                } else if let credits = usage?.credits {
                    CreditsLine(credits: credits)
                }

                if let renewal = sub.upcomingRenewal() {
                    let soon = Fmt.daysUntil(renewal) <= state.reminderDays
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                        Text("Renews \(Fmt.shortDate(renewal)) · \(Fmt.renewalPhrase(renewal))")
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(soon ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .contextMenu { rowActions(sub) }
        .accessibilityActions { rowActions(sub) }
    }

    @ViewBuilder private func rowActions(_ sub: Subscription) -> some View {
        if let url = tool.subscriptionURL {
            Button("Open Account Page") { NSWorkspace.shared.open(url) }
        }
        if tool.supportsAutoFetch, sub.usageMode == .automatic {
            Button("Refresh") { Task { await state.refresh(tool); state.publish() } }
        }
        Button("\(tool.displayName) Settings…") { openSettings(tool) }
    }

    private func headlineUsed(_ usage: ToolUsage?) -> Double? {
        usage?.primaryUsedPercent
    }

    /// Short status + one clear action instead of a paragraph of error text.
    @ViewBuilder private func statusAction(_ usage: ToolUsage?) -> some View {
        let manual = state.binding(tool).usageMode == .manual || !tool.supportsAutoFetch
        HStack(spacing: 6) {
            Text(manual ? LocalizedStringKey("No value") : LocalizedStringKey("Not connected"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Button(manual ? LocalizedStringKey("Enter") : LocalizedStringKey("Connect")) { openSettings(tool) }
                .controlSize(.small)
        }
        .help(Text(verbatim: usage?.error ?? ""))
    }
}

/// One limit: label, used bar, used percent, time to reset.
private struct WindowLine: View {
    let window: UsageWindow

    var body: some View {
        HStack(spacing: 8) {
            Text(window.label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 80, alignment: .leading)
            CapacityBar(used: window.usedPercent)
            Text(Fmt.percent(window.usedPercent))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(UsageLevel(used: window.usedPercent).textColor)
                .frame(width: 34, alignment: .trailing)
            // Ticks every minute while the panel is open, so the countdown never goes stale.
            TimelineView(.everyMinute) { context in
                Text(window.resetsAt.map { Fmt.resetText($0, now: context.date) } ?? "")
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 86, alignment: .trailing)
        }
        .help(Text(verbatim: window.resetsAt.map { String(localized: "\(window.label): \(Fmt.percent(window.usedPercent)) used, resets \($0.formatted(date: .abbreviated, time: .shortened))") } ?? ""))
    }
}

struct CreditsLine: View {
    let credits: Credits

    var body: some View {
        HStack(spacing: 8) {
            Text("\(credits.unit) left")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            if let used = credits.usedPercent {
                CapacityBar(used: used)
            } else {
                Spacer()
            }
            Text(amount)
                .font(.system(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 62, alignment: .trailing)
        }
    }

    private var amount: String {
        let fmt = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0)).locale(Fmt.locale)
        if let total = credits.total { return "\(credits.remaining.formatted(fmt)) / \(total.formatted(fmt))" }
        return credits.remaining.formatted(fmt)
    }
}
