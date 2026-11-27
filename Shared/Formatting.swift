import Foundation
import SwiftUI

enum Fmt {
    static let tr = Locale(identifier: "tr_TR")

    static func tryAmount(_ value: Double, fractionDigits: Int = 0) -> String {
        value.formatted(.currency(code: "TRY").locale(tr).precision(.fractionLength(fractionDigits)))
    }

    static func price(_ value: Double, _ currency: Currency) -> String {
        let digits = value.rounded() == value ? 0 : 2
        return value.formatted(.currency(code: currency.rawValue).locale(tr).precision(.fractionLength(digits)))
    }

    static func percent(_ value: Double) -> String {
        "%\(Int(value.rounded()))"
    }

    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(tr))
    }

    /// "3 sa 12 dk", "2 gün", "şimdi". Minutes round UP, like the providers' own UIs
    /// (36 min 59 s left reads "37 dk", never "36 dk").
    static func countdown(to date: Date, now: Date = .now) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return "şimdi" }
        let minutes = Int((seconds / 60).rounded(.up))
        let hours = minutes / 60
        let days = hours / 24
        if days >= 2 { return "\(days) gün" }
        if hours >= 1 { return minutes % 60 == 0 ? "\(hours) sa" : "\(hours) sa \(minutes % 60) dk" }
        return "\(minutes) dk"
    }

    /// Wall-clock time of a reset: "02:00" today/tomorrow within a day, else "4 Ara 20:00".
    static func resetClock(_ date: Date, now: Date = .now) -> String {
        if date.timeIntervalSince(now) < 20 * 3600 {
            return date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(tr))
        }
        return date.formatted(.dateTime.day().month(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(tr))
    }

    /// Panel form: "02:00 · 37 dk" for short windows, "4 Ara 20:00" for long ones.
    static func resetText(_ date: Date, now: Date = .now) -> String {
        if date <= now { return "şimdi" }
        if date.timeIntervalSince(now) < 20 * 3600 {
            return "\(resetClock(date, now: now)) · \(countdown(to: date, now: now))"
        }
        return resetClock(date, now: now)
    }

    static func daysUntil(_ date: Date, now: Date = .now) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0
    }

    /// Compact form for tight spaces: "bugün", "yarın", "5 gün".
    static func renewalShort(_ date: Date, now: Date = .now) -> String {
        let days = daysUntil(date, now: now)
        switch days {
        case ..<0: return "geçti"
        case 0: return "bugün"
        case 1: return "yarın"
        default: return "\(days) gün"
        }
    }

    static func renewalPhrase(_ date: Date, now: Date = .now) -> String {
        let days = daysUntil(date, now: now)
        switch days {
        case ..<0: return "geçti"
        case 0: return "bugün"
        case 1: return "yarın"
        default: return "\(days) gün sonra"
        }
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
        .accessibilityValue("%\(Int(used.rounded())) kullanıldı")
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
