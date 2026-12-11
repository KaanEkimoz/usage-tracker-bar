import Foundation
import UserNotifications

/// Local reminders N days before each renewal, at 10:00.
enum Notifications {
    static let prefix = "renewal."

    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func schedule(_ items: [(ToolID, Date, Subscription)], daysBefore: Int,
                         rates: ExchangeRates, secondaryCurrency: Currency) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let old = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)

            let cal = Calendar.current
            for (tool, _, sub) in items {
                // Next two cycles so a reminder exists even right after a renewal passes.
                // Counted from the anchor so Jan 31 → Feb 28 → Mar 31 (see Subscription.renewal).
                guard let first = sub.upcomingRenewalCycle(calendar: cal)?.cycle else { continue }
                for cycle in 0..<2 {
                    guard let date = sub.renewal(cycle: first + cycle, calendar: cal),
                          let fireDay = cal.date(byAdding: .day, value: -daysBefore, to: date) else { continue }
                    var comps = cal.dateComponents([.year, .month, .day], from: fireDay)
                    comps.hour = 10
                    guard let fire = cal.date(from: comps), fire > .now else { continue }

                    let content = UNMutableNotificationContent()
                    content.title = String(localized: "\(tool.displayName) renews soon")
                    let price = Fmt.price(sub.price, sub.currency)
                    let equivalent: String
                    if sub.currency != secondaryCurrency, let converted = rates.convert(sub.billingAmount, to: secondaryCurrency) {
                        equivalent = " (≈ \(Fmt.price(converted, secondaryCurrency, rounded: true)))"
                    } else {
                        equivalent = ""
                    }
                    let plan = sub.plan.isEmpty ? String(localized: "Subscription") : sub.plan
                    content.body = String(localized: "\(plan) renews \(Fmt.renewalPhrase(date, now: fireDay)) on \(Fmt.shortDate(date)): \(price)\(equivalent)")
                    content.sound = .default
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                    center.add(UNNotificationRequest(identifier: "\(prefix)\(tool.rawValue).\(cycle)", content: content, trigger: trigger))
                }
            }
        }
    }
}
