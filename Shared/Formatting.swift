import Foundation
import SwiftUI

/// All formatting follows the user's macOS language and region.
enum Fmt {
    static var locale: Locale { .autoupdatingCurrent }

    static func currencyName(_ currency: Currency) -> String {
        let code = currency.rawValue
        return locale.localizedString(forCurrencyCode: code).map { "\(code) · \($0)" } ?? code
    }

    static func price(_ value: Double, _ currency: Currency, rounded: Bool = false) -> String {
        let amount = rounded ? value.rounded() : value
        let digits = amount.rounded() == amount ? 0 : 2
        // Keep other dollar currencies unambiguous beside a USD price.
        return amount.formatted(.currency(code: currency.rawValue)
            .presentation(currency == .CAD || currency == .AUD ? .isoCode : .narrow).locale(locale)
            .precision(.fractionLength(digits)))
    }

    static func secondaryPrice(_ cost: DisplayCost) -> String? {
        guard let amount = cost.secondary, amount != 0 else { return nil }
        return "≈ \(price(amount, cost.secondaryCurrency, rounded: true))"
    }

    static func costLine(_ cost: DisplayCost, fallback: CurrencyAmount? = nil, period: BillingPeriod? = nil) -> String {
        let suffix = period?.suffix ?? ""
        if let usd = cost.usd {
            return [price(usd, .USD) + suffix, secondaryPrice(cost)].compactMap { $0 }.joined(separator: " · ")
        }
        return fallback.map { price($0.value, $0.currency) + suffix } ?? "—"
    }

    /// "%12" in Turkish, "12%" in English.
    static func percent(_ value: Double) -> String {
        (value / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }

    /// "1 sa 12 dk" / "1 hr, 12 min", "2 gün" / "2 days". Minutes round UP, like the
    /// providers' own UIs (36 min 59 s left reads 37, never 36).
    static func countdown(to date: Date, now: Date = .now) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return String(localized: "now") }
        let minutes = Int((seconds / 60).rounded(.up))
        let days = minutes / 1440
        if days >= 2 {
            return Duration.seconds(days * 86400).formatted(.units(allowed: [.days], width: .wide).locale(locale))
        }
        return Duration.seconds(minutes * 60).formatted(
            .units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 2).locale(locale))
    }

    /// Wall-clock time of a reset: "02:00" within the day, "Prş 21:09" / "Thu 9:09 PM" within
    /// the week, else "12 Ara" / "Dec 12". Respects the user's 12/24-hour setting.
    static func resetClock(_ date: Date, now: Date = .now) -> String {
        let interval = date.timeIntervalSince(now)
        if interval < 20 * 3600 {
            return date.formatted(.dateTime.hour().minute().locale(locale))
        }
        if interval < 6.5 * 86400 {
            return date.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(locale))
        }
        return date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    /// Panel form: "02:00 · 37 dk" for short windows, "4 Ara 20:00" for long ones.
    static func resetText(_ date: Date, now: Date = .now) -> String {
        if date <= now { return String(localized: "now") }
        if date.timeIntervalSince(now) < 20 * 3600 {
            // The clock already gives the exact time, so past an hour the countdown only needs hours.
            let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
            let left = minutes >= 60
                ? Duration.seconds((minutes / 60) * 3600).formatted(.units(allowed: [.hours], width: .abbreviated).locale(locale))
                : countdown(to: date, now: now)
            return "\(resetClock(date, now: now)) · \(left)"
        }
        return resetClock(date, now: now)
    }

    static func daysUntil(_ date: Date, now: Date = .now) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0
    }

    /// "bugün" / "today", "yarın" / "tomorrow", "5 gün sonra" / "in 5 days".
    static func renewalPhrase(_ date: Date, now: Date = .now) -> String {
        let days = daysUntil(date, now: now)
        if days < 0 { return String(localized: "passed") }
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        f.dateTimeStyle = .named
        f.unitsStyle = .full
        return f.localizedString(from: DateComponents(day: days))
    }

    /// Compact form for tight spaces: "bugün", "yarın", "5 gün" / "today", "tomorrow", "5 days".
    static func renewalShort(_ date: Date, now: Date = .now) -> String {
        let days = daysUntil(date, now: now)
        if days <= 1 { return renewalPhrase(date, now: now) }
        return Duration.seconds(days * 86400).formatted(.units(allowed: [.days], width: .wide).locale(locale))
    }

    static func relative(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named).locale(locale))
    }
}

/// Color carries meaning only when something needs attention:
/// calm graphite while there's room, orange when getting full, red when nearly out.
enum UsageLevel {
    case calm, high, critical

    init(used: Double) {
        switch used {
        case 90...: self = .critical
        case 75...: self = .high
        default: self = .calm
        }
    }

    var color: Color {
        switch self {
        case .calm: Color.primary.opacity(0.62)
        case .high: .orange
        case .critical: .red
        }
    }

    /// Text color for the headline number.
    var textColor: Color {
        switch self {
        case .calm: .primary
        case .high: .orange
        case .critical: .red
        }
    }
}

enum UsageColor {
    static func forUsed(_ used: Double) -> Color { UsageLevel(used: used).color }
}

/// Thin bar showing how much is USED (matches how Claude, ChatGPT etc. report it).
struct CapacityBar: View {
    let used: Double
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule()
                    .fill(UsageLevel(used: used).color)
                    .frame(width: geo.size.width * min(1, max(0, used / 100)))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue(String(localized: "\(Fmt.percent(used)) used"))
    }
}

/// Batteries-widget style ring: track + used arc, content in the middle.
struct CapacityRing<Content: View>: View {
    let used: Double?
    var lineWidth: CGFloat = 4
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: lineWidth)
            if let used {
                Circle()
                    .trim(from: 0, to: min(1, max(0, used / 100)))
                    .stroke(UsageLevel(used: used).color,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            content
        }
        .padding(lineWidth / 2)
    }
}
