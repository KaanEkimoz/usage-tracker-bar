import AppKit
import SwiftUI

struct MenuPanel: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(spacing: 8) {
                    if state.enabledTools.isEmpty {
                        Text("Ayarlar'dan takip edilecek araçları seçin.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 24)
                    }
                    ForEach(state.enabledTools) { tool in
                        ToolCard(tool: tool)
                    }
                }
                .padding(10)
            }
            .frame(maxHeight: 520)
            Divider()
            footer
        }
        .frame(width: 360)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Aylık toplam")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(Fmt.tryAmount(state.totalMonthlyTRY))
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if state.effectiveUsdTry > 0 {
                    Text("1 $ = \(state.effectiveUsdTry.formatted(.number.precision(.fractionLength(2)).locale(Fmt.tr))) ₺")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let next = nextRenewal {
                    Text("Sıradaki: \(next.0.shortName), \(Fmt.renewalPhrase(next.1))")
                        .font(.caption)
                        .foregroundStyle(Fmt.daysUntil(next.1) <= state.reminderDays ? .orange : .secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var nextRenewal: (ToolID, Date)? {
        state.enabledTools
            .compactMap { t in state.binding(t).upcomingRenewal().map { (t, $0) } }
            .min { $0.1 < $1.1 }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                Task { await state.refreshAll() }
            } label: {
                Label("Yenile", systemImage: "arrow.clockwise")
            }
            .disabled(!state.refreshing.isEmpty)
            if let last = state.lastRefresh {
                Text(last.formatted(.relative(presentation: .named).locale(Fmt.tr)))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button {
                openWindow(id: "settings")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Image(systemName: "gearshape")
            }
            .help("Ayarlar")
            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .help("Çıkış")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

struct ToolCard: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow
    let tool: ToolID

    var body: some View {
        let sub = state.binding(tool)
        let usage = state.displayUsage(tool)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                ToolIcon(tool: tool, size: 16)
                Text(tool.displayName)
                    .font(.system(size: 13, weight: .semibold))
                if !sub.plan.isEmpty {
                    Text(sub.plan)
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
                Spacer()
                if state.refreshing.contains(tool) {
                    ProgressView().controlSize(.mini)
                }
                if sub.price > 0 {
                    Text(Fmt.price(sub.price, sub.currency) + (sub.period == .yearly ? "/yıl" : "/ay"))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            if let usage {
                ForEach(usage.windows.prefix(3)) { window in
                    UsageBar(window: window)
                }
                if let credits = usage.credits, usage.windows.isEmpty || tool == .codex {
                    CreditsLine(credits: credits)
                }
                // A failed refresh keeps the last good numbers; only flag it when nothing usable is shown.
                if let error = usage.error,
                   usage.windows.isEmpty && usage.credits == nil || usage.fetchedAt < .now.addingTimeInterval(-30 * 60) {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            } else {
                Button(tool.supportsAutoFetch ? "Veri bekleniyor…" : "Kullanımı elle girin") {
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.link)
                .font(.caption)
            }

            HStack {
                if let renewal = sub.upcomingRenewal() {
                    let days = Fmt.daysUntil(renewal)
                    Label("Yenileme \(Fmt.shortDate(renewal)) · \(Fmt.renewalPhrase(renewal))", systemImage: "calendar")
                        .foregroundStyle(days <= state.reminderDays ? .orange : .secondary)
                }
                Spacer()
                if sub.price > 0, sub.currency == .USD || sub.period == .yearly {
                    Text("≈ \(Fmt.tryAmount(sub.monthlyCostTRY(usdTry: state.effectiveUsdTry)))/ay")
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
            .font(.caption2)
            .labelStyle(.titleAndIcon)
        }
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator.opacity(0.5)))
        .contextMenu {
            if let url = tool.subscriptionURL {
                Button("Hesap sayfasını aç") { NSWorkspace.shared.open(url) }
            }
            if tool.supportsAutoFetch {
                Button("Bu aracı yenile") { Task { await state.refresh(tool); state.publish() } }
            }
        }
    }
}

struct UsageBar: View {
    let window: UsageWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(window.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Fmt.percent(window.remainingPercent)) kaldı")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                if let reset = window.resetsAt, reset > .now {
                    Text("· \(Fmt.countdown(to: reset))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            ProgressBar(used: window.usedPercent)
        }
    }
}

struct ProgressBar: View {
    let used: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                // Fill shows what is LEFT, colored by how much is used.
                Capsule()
                    .fill(UsageColor.forUsed(used))
                    .frame(width: geo.size.width * min(1, max(0, (100 - used) / 100)))
            }
        }
        .frame(height: 5)
        .animation(.easeOut(duration: 0.25), value: used)
    }
}

struct CreditsLine: View {
    let credits: Credits

    var body: some View {
        HStack {
            Text("Kalan \(credits.unit)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(amount)
                .font(.caption.weight(.medium))
                .monospacedDigit()
        }
        if let used = credits.usedPercent {
            ProgressBar(used: used)
        }
    }

    private var amount: String {
        let fmt = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0)).locale(Fmt.tr)
        if let total = credits.total { return "\(credits.remaining.formatted(fmt)) / \(total.formatted(fmt))" }
        return credits.remaining.formatted(fmt)
    }
}
