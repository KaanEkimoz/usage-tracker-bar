import Foundation
import UserNotifications

/// Local reminders N days before each renewal, at 10:00.
enum Notifications {
    static let prefix = "renewal."

    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    @MainActor
    static func remindAboutWeeklyQuota(_ candidates: [(ToolID, UsageWindow)]) async {
        let now = Date.now
        let hour = Calendar.current.component(.hour, from: now)
        let defaults = UserDefaults.standard
        let key = "lastWeeklyQuotaReminder"
        let week: TimeInterval = 7 * 86400
        guard (10..<20).contains(hour),
              now.timeIntervalSince(defaults.object(forKey: key) as? Date ?? .distantPast) >= week else { return }
        let eligible = candidates.compactMap { tool, window -> (ToolID, UsageWindow, Date)? in
            guard let reset = window.resetsAt else { return nil }
            let remaining = reset.timeIntervalSince(now)
            guard (0 < remaining && remaining <= 3 * 86400),
                  (0...100).contains(window.usedPercent) else { return nil }
            // Compare with an even seven-day pace. A one-day gap leaves room for bursts of usage.
            let expected = 100 * (1 - remaining / week)
            guard expected - window.usedPercent >= 100.0 / 7 else { return nil }
            return (tool, window, reset)
        }
        guard let (tool, window, reset) = eligible.min(by: { $0.2 < $1.2 }) else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional,
              defaults.object(forKey: "weeklyReminders") as? Bool != false else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(tool.displayName) weekly quota")
        let remaining = Fmt.percent(window.remainingPercent)
        let timeLeft = Fmt.countdown(to: reset, now: now)
        content.body = String(localized: "\(remaining) left. You still have \(timeLeft) to use it.")
        let request = UNNotificationRequest(identifier: "weekly-quota", content: content, trigger: nil)
        do {
            try await center.add(request)
            defaults.set(now, forKey: key)
        } catch {
            // Retry on a later refresh if macOS didn't accept the request.
        }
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
