import AppKit
import SwiftUI

/// Menu bar panel. Answers two questions at a glance:
/// how much is left in each tool, and what all of it costs per month.
struct MenuPanel: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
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
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Aylık toplam")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(Fmt.tryAmount(state.totalMonthlyTRY))
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .tracking(-0.6)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: state.totalMonthlyTRY))
                    .animation(.smooth(duration: 0.35), value: state.totalMonthlyTRY)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 12)
            if let next = nextRenewal {
                let soon = Fmt.daysUntil(next.1) <= state.reminderDays
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Sıradaki yenileme")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        ToolTile(tool: next.0, size: 14)
                        Text("\(next.0.shortName) · \(Fmt.renewalPhrase(next.1))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(soon ? .orange : .primary)
                    }
                }
            }
        }
    }

    private var subtitle: String {
        let paid = state.enabledTools.filter { state.binding($0).price > 0 }.count
        var parts = ["\(paid) ücretli abonelik"]
        if state.effectiveUsdTry > 0 {
            parts.append("1 $ = \(state.effectiveUsdTry.formatted(.number.precision(.fractionLength(2)).locale(Fmt.tr))) ₺")
        }
        return parts.joined(separator: " · ")
    }

    private var nextRenewal: (ToolID, Date)? {
        state.enabledTools
            .compactMap { t in state.binding(t).upcomingRenewal().map { (t, $0) } }
            .min { $0.1 < $1.1 }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.slash")
                .font(.system(size: 24))
                .foregroundStyle(.tertiary)
            Text("Takip edilen araç yok")
                .font(.system(size: 13, weight: .semibold))
            Button("Araç Seç…") { openSettings(nil) }
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            RefreshButton()
            Spacer()
            Button("Ayarlar…") { openSettings(nil) }
                .keyboardShortcut(",", modifiers: .command)
            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .help("Usage Tracker'dan çık")
            .keyboardShortcut("q", modifiers: .command)
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func openSettings(_ tool: ToolID?) {
        state.settingsFocus = tool
        openWindow(id: "settings")
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct RefreshButton: View {
    @Environment(AppState.self) private var state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let busy = !state.refreshing.isEmpty
        Button {
            Task { await state.refreshAll() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(busy && !reduceMotion ? 360 : 0))
                    .animation(busy && !reduceMotion ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                               value: busy)
                Group {
                    if busy {
                        Text("Yenileniyor…")
                    } else if let last = state.lastRefresh {
                        Text("Güncellendi \(last.formatted(.relative(presentation: .named).locale(Fmt.tr)))")
                    } else {
                        Text("Yenile")
                    }
                }
                .foregroundStyle(.secondary)
            }
        }
        .disabled(busy)
        .help("Tümünü yenile (⌘R)")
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
    let tool: ToolID
    let openSettings: (ToolID?) -> Void

    var body: some View {
        let sub = state.binding(tool)
        let usage = state.displayUsage(tool)
        let windows = Array(usage?.windows.prefix(3) ?? [])
        let headline = headlineUsed(usage)
        // Name the limit the big number belongs to, so "%12" can't be misread.
        let headlineLabel = windows.count > 1
            ? windows.max(by: { $0.usedPercent < $1.usedPercent }).map { "\($0.label) · kullanıldı" } ?? "kullanıldı"
            : "kullanıldı"

        HStack(alignment: .top, spacing: 12) {
            ToolTile(tool: tool, size: 28)

            VStack(alignment: .leading, spacing: 7) {
                // Title line: name + plan, headline used % (tightest limit) on the right.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tool.displayName)
                            .font(.system(size: 13, weight: .semibold))
                        Text(planLine(sub))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if let headline {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(Fmt.percent(headline))
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(UsageLevel(used: headline).textColor)
                                .contentTransition(.numericText(value: headline))
                                .animation(.smooth(duration: 0.35), value: headline)
                            Text(headlineLabel)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } else if state.refreshing.contains(tool) {
                        ProgressView().controlSize(.small)
                    } else {
                        statusAction(usage)
                    }
                }

                if windows.count > 0 {
                    VStack(spacing: 5) {
                        ForEach(windows) { WindowLine(window: $0) }
                    }
                } else if let credits = usage?.credits {
                    CreditsLine(credits: credits)
                }

                if let renewal = sub.upcomingRenewal() {
                    let soon = Fmt.daysUntil(renewal) <= state.reminderDays
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                        Text("\(Fmt.shortDate(renewal)) tarihinde yenilenir · \(Fmt.renewalPhrase(renewal))")
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(soon ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .contextMenu {
            if let url = tool.subscriptionURL {
                Button("Hesap Sayfasını Aç") { NSWorkspace.shared.open(url) }
            }
            if tool.supportsAutoFetch, sub.usageMode == .automatic {
                Button("Yenile") { Task { await state.refresh(tool); state.publish() } }
            }
            Button("\(tool.displayName) Ayarları…") { openSettings(tool) }
        }
    }

    private func headlineUsed(_ usage: ToolUsage?) -> Double? {
        usage?.primaryUsedPercent
    }

    private func planLine(_ sub: Subscription) -> String {
        var parts: [String] = []
        parts.append(sub.plan.isEmpty ? "Plan girilmedi" : sub.plan)
        if sub.price > 0 {
            parts.append(Fmt.price(sub.price, sub.currency) + (sub.period == .yearly ? "/yıl" : "/ay"))
            if sub.currency == .USD || sub.period == .yearly {
                parts.append("≈ \(Fmt.tryAmount(sub.monthlyCostTRY(usdTry: state.effectiveUsdTry)))/ay")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// Short status + one clear action instead of a paragraph of error text.
    @ViewBuilder private func statusAction(_ usage: ToolUsage?) -> some View {
        let manual = state.binding(tool).usageMode == .manual || !tool.supportsAutoFetch
        HStack(spacing: 6) {
            Text(manual ? "Değer yok" : "Bağlı değil")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Button(manual ? "Gir" : "Bağlan") { openSettings(tool) }
                .controlSize(.small)
        }
        .help(usage?.error ?? "")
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
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .frame(width: 86, alignment: .trailing)
        }
        .help(window.resetsAt.map { "\(window.label): %\(Int(window.usedPercent.rounded())) kullanıldı, \($0.formatted(date: .abbreviated, time: .shortened)) sıfırlanır" } ?? "")
    }
}

struct CreditsLine: View {
    let credits: Credits

    var body: some View {
        HStack(spacing: 8) {
            Text("Kalan \(credits.unit)")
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
        let fmt = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0)).locale(Fmt.tr)
        if let total = credits.total { return "\(credits.remaining.formatted(fmt)) / \(total.formatted(fmt))" }
        return credits.remaining.formatted(fmt)
    }
}
