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

enum UsageColor {
    /// Color for a *used* percent: calm until it gets tight.
    static func forUsed(_ used: Double) -> Color {
        switch used {
        case ..<70: .accentColor
        case ..<90: .orange
        default: .red
        }
    }
}
