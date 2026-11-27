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

    /// "3 sa 12 dk", "2 gün", "şimdi".
    static func countdown(to date: Date, now: Date = .now) -> String {
        let seconds = Int(date.timeIntervalSince(now))
        if seconds <= 60 { return "şimdi" }
        let minutes = seconds / 60
        let hours = minutes / 60
        let days = hours / 24
        if days >= 2 { return "\(days) gün" }
        if hours >= 1 { return "\(hours) sa \(minutes % 60) dk" }
        return "\(minutes) dk"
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
/// calm graphite while there's room, orange when running low, red when nearly out.
enum UsageLevel {
    case calm, low, critical

    init(remaining: Double) {
        switch remaining {
        case ..<10: self = .critical
        case ..<25: self = .low
        default: self = .calm
        }
    }

    var color: Color {
        switch self {
        case .calm: Color.primary.opacity(0.62)
        case .low: .orange
        case .critical: .red
        }
    }

    /// Text color for the headline number.
    var textColor: Color {
        switch self {
        case .calm: .primary
        case .low: .orange
        case .critical: .red
        }
    }
}

enum UsageColor {
    static func forUsed(_ used: Double) -> Color { UsageLevel(remaining: 100 - used).color }
}

/// Thin capacity bar showing what is LEFT.
struct CapacityBar: View {
    let remaining: Double
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule()
                    .fill(UsageLevel(remaining: remaining).color)
                    .frame(width: geo.size.width * min(1, max(0, remaining / 100)))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue("%\(Int(remaining.rounded())) kaldı")
    }
}

/// Batteries-widget style ring: track + remaining arc, content in the middle.
struct CapacityRing<Content: View>: View {
    let remaining: Double?
    var lineWidth: CGFloat = 4
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: lineWidth)
            if let remaining {
                Circle()
                    .trim(from: 0, to: min(1, max(0, remaining / 100)))
                    .stroke(UsageLevel(remaining: remaining).color,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            content
        }
        .padding(lineWidth / 2)
    }
}
