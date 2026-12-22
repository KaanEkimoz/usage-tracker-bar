import Foundation

/// The AI tools this app tracks.
enum ToolID: String, CaseIterable, Codable, Identifiable, Sendable {
    case claude, codex, copilot, gemini, antigravity, grok, elevenlabs, higgsfield, meshy, flow

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "ChatGPT / Codex"
        case .copilot: "GitHub Copilot"
        case .gemini: "Gemini"
        case .antigravity: "Antigravity"
        case .grok: "Grok"
        case .elevenlabs: "ElevenLabs"
        case .higgsfield: "Higgsfield"
        case .meshy: "Meshy"
        case .flow: "Google Flow"
        }
    }

    var shortName: String {
        switch self {
        case .codex: "Codex"
        case .copilot: "Copilot"
        case .flow: "Flow"
        default: displayName
        }
    }

    /// SF Symbol used as a neutral, brand-free icon.
    var symbol: String {
        switch self {
        case .claude: "sparkle"
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .copilot: "person.crop.circle"
        case .gemini: "diamond"
        case .antigravity: "arrow.up.circle"
        case .grok: "bolt"
        case .elevenlabs: "waveform"
        case .higgsfield: "film"
        case .meshy: "cube.fill"
        case .flow: "video"
        }
    }

    /// Whether usage can be fetched automatically.
    var supportsAutoFetch: Bool { self != .higgsfield && self != .flow }

    var subscriptionURL: URL? {
        switch self {
        case .claude: URL(string: "https://claude.ai/settings/usage")
        case .codex: URL(string: "https://chatgpt.com/codex/settings/usage")
        case .copilot: URL(string: "https://github.com/settings/copilot")
        case .gemini: URL(string: "https://one.google.com/settings")
        case .antigravity: URL(string: "https://antigravity.google")
        case .grok: URL(string: "https://grok.com")
        case .elevenlabs: URL(string: "https://elevenlabs.io/app/subscription")
        case .higgsfield: URL(string: "https://higgsfield.ai")
        case .meshy: URL(string: "https://www.meshy.ai/settings/subscription")
        case .flow: URL(string: "https://flow.google.com")
        }
    }
}

enum Currency: String, CaseIterable, Codable, Sendable, Identifiable {
    case USD, TRY, EUR, GBP, CAD, AUD, CHF, JPY
    var id: String { rawValue }

    static var secondaryChoices: [Currency] { allCases.filter { $0 != .USD } }
}

struct CurrencyAmount {
    let value: Double
    let currency: Currency

    static func forMonthlyTotal(_ entries: [(tool: ToolID, plan: String, amount: CurrencyAmount)]) -> [CurrencyAmount] {
        let pro = "Google AI Pro"
        func isGoogleAIPro(_ plan: String) -> Bool {
            plan.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(pro) == .orderedSame
        }
        let geminiCoversBundle = entries.contains {
            $0.tool == .gemini && isGoogleAIPro($0.plan) && $0.amount.value > 0
        }
        return entries.compactMap {
            if geminiCoversBundle && $0.tool == .antigravity && isGoogleAIPro($0.plan) { return nil }
            return $0.amount
        }
    }
}

struct DisplayCost {
    let usd: Double?
    let secondary: Double?
    let secondaryCurrency: Currency
}

/// Units of each currency per one USD. A missing rate is distinct from a zero price.
struct ExchangeRates: Codable, Sendable {
    var perUSD: [String: Double] = [:]

    func rate(for currency: Currency) -> Double? {
        if currency == .USD { return 1 }
        guard let rate = perUSD[currency.rawValue], rate.isFinite, rate > 0 else { return nil }
        return rate
    }

    func convert(_ amount: CurrencyAmount, to currency: Currency) -> Double? {
        guard amount.value.isFinite else { return nil }
        if amount.value == 0 || currency == amount.currency { return amount.value }
        guard let from = rate(for: amount.currency), let to = rate(for: currency) else { return nil }
        let result = amount.value / from * to
        return result.isFinite ? result : nil
    }

    func cost(for amount: CurrencyAmount, secondary currency: Currency) -> DisplayCost {
        DisplayCost(usd: convert(amount, to: .USD), secondary: convert(amount, to: currency), secondaryCurrency: currency)
    }

    func total(for amounts: [CurrencyAmount], secondary currency: Currency) -> DisplayCost {
        func sum(in target: Currency) -> Double? {
            var total = 0.0
            for amount in amounts {
                guard let converted = convert(amount, to: target) else { return nil }
                total += converted
            }
            return total.isFinite ? total : nil
        }
        return DisplayCost(usd: sum(in: .USD), secondary: sum(in: currency), secondaryCurrency: currency)
    }
}

enum BillingPeriod: String, CaseIterable, Codable, Sendable, Identifiable {
    case monthly, yearly
    var id: String { rawValue }
    var title: String { self == .monthly ? String(localized: "Monthly") : String(localized: "Yearly") }
    var suffix: String { self == .monthly ? String(localized: "/mo") : String(localized: "/yr") }

    func monthlyPrice(_ price: Double) -> Double { self == .yearly ? price / 12 : price }
}

/// How the usage value of a tool is obtained.
enum UsageMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case automatic, manual
    var id: String { rawValue }
}

/// User-entered subscription data for one tool.
struct Subscription: Codable, Equatable, Sendable {
    var enabled: Bool = true
    var plan: String = ""
    var price: Double = 0
    var currency: Currency = .USD
    var period: BillingPeriod = .monthly
    var nextRenewal: Date?
    var usageMode: UsageMode = .automatic
    var useGeminiWebUsage: Bool? = nil
    /// Manual usage: used percent (0...100) when credits are not used.
    var manualUsedPercent: Double?
    /// Manual credits (e.g. Higgsfield).
    var manualCreditsRemaining: Double?
    var manualCreditsTotal: Double?
    var manualUpdatedAt: Date?

    /// The upcoming renewal, rolled forward past today.
    /// The n-th renewal counted from the anchor date the user entered.
    ///
    /// Monthly plans renew on the same calendar day each month (not every 30 days). When that
    /// day doesn't exist (the 31st in April, the 29th–31st in February) the renewal falls on the
    /// month's last day and returns to the original day the next month: Jan 31 → Feb 28 → Mar 31.
    /// This is how the App Store and Stripe (Claude's web billing) handle it. Always counting
    /// from the anchor avoids drifting to the 28th after February. Yearly: Feb 29 → Feb 28.
    func renewal(cycle n: Int, calendar: Calendar = .current) -> Date? {
        guard let anchor = nextRenewal else { return nil }
        return calendar.date(byAdding: period == .monthly ? .month : .year, value: n, to: anchor)
    }

    /// First renewal on or after today, plus how many cycles past the anchor it is.
    func upcomingRenewalCycle(now: Date = .now, calendar: Calendar = .current) -> (date: Date, cycle: Int)? {
        guard nextRenewal != nil else { return nil }
        let today = calendar.startOfDay(for: now)
        for n in 0..<1200 {
            guard let date = renewal(cycle: n, calendar: calendar) else { return nil }
            if calendar.startOfDay(for: date) >= today { return (date, n) }
        }
        return nil
    }

    func upcomingRenewal(now: Date = .now, calendar: Calendar = .current) -> Date? {
        upcomingRenewalCycle(now: now, calendar: calendar)?.date
    }

    var billingAmount: CurrencyAmount { CurrencyAmount(value: price, currency: currency) }
    var monthlyAmount: CurrencyAmount { CurrencyAmount(value: period.monthlyPrice(price), currency: currency) }
}

/// Localized names for limit windows; labels are stored already localized in snapshots.
enum WindowLabel {
    static var fiveHour: String { String(localized: "5 hours") }
    static var weekly: String { String(localized: "Weekly") }
    static func weekly(_ model: String) -> String { String(localized: "Weekly \(model)") }
    static func daily(_ model: String) -> String { String(localized: "Daily \(model)") }
    static func days(_ n: Int) -> String { String(localized: "\(n) days") }
    static func hours(_ n: Int) -> String { String(localized: "\(n) hours") }
}

/// A single limit window, e.g. "5 hours" or "Weekly".
struct UsageWindow: Codable, Equatable, Sendable, Identifiable {
    var label: String
    var usedPercent: Double
    var resetsAt: Date?
    var isWeekly: Bool? = nil
    var group: String? = nil
    var id: String { qualifiedLabel }
    var qualifiedLabel: String { group.map { "\($0) · \(label)" } ?? label }

    var remainingPercent: Double { max(0, min(100, 100 - usedPercent)) }
}

struct Credits: Codable, Equatable, Sendable {
    var remaining: Double
    var total: Double?
    var unit: String = String(localized: "credits")

    var usedPercent: Double? {
        guard let total, total > 0 else { return nil }
        return max(0, min(100, (total - remaining) / total * 100))
    }
}

/// Usage result for one tool.
struct ToolUsage: Codable, Equatable, Sendable {
    var windows: [UsageWindow] = []
    var credits: Credits?
    var detectedPlan: String?
    var fetchedAt: Date = .now
    var error: String?
    var isManual = false

    var weeklyWindow: UsageWindow? {
        let weekly = windows.filter { $0.isWeekly == true && $0.usedPercent.isFinite }
        return weekly.first { $0.group == nil && $0.label == WindowLabel.weekly }
            ?? weekly.max { $0.usedPercent < $1.usedPercent }
    }

    /// The most constrained window drives the headline percent.
    var primaryUsedPercent: Double? {
        if let max = windows.map(\.usedPercent).max() { return max }
        return credits?.usedPercent
    }

    var primaryWindowLabel: String? {
        windows.max(by: { $0.usedPercent < $1.usedPercent })?.qualifiedLabel
    }

    var primaryReset: Date? {
        windows.max(by: { $0.usedPercent < $1.usedPercent })?.resetsAt
    }
}

/// Everything the menu panel and widget need, written to the App Group.
struct DashboardSnapshot: Codable, Sendable {
    struct Row: Codable, Sendable, Identifiable {
        var tool: ToolID
        var plan: String
        var price: Double
        var currency: Currency
        var period: BillingPeriod
        var renewal: Date?
        var usage: ToolUsage?
        var id: String { tool.rawValue }
    }

    var rows: [Row]
    var exchangeRates: ExchangeRates? = nil
    var secondaryCurrency: Currency? = nil
    // The previous widget snapshot saved just the USD/TRY rate.
    var usdTry: Double? = nil
    var generatedAt: Date

    static let empty = DashboardSnapshot(rows: [], generatedAt: .distantPast)

    var monthlyTotal: DisplayCost {
        let rates = exchangeRates ?? ExchangeRates(perUSD: usdTry.map { ["TRY": $0] } ?? [:])
        let amounts = CurrencyAmount.forMonthlyTotal(rows.map {
            ($0.tool, $0.plan, CurrencyAmount(value: $0.period.monthlyPrice($0.price), currency: $0.currency))
        })
        return rates.total(for: amounts, secondary: secondaryCurrency ?? .TRY)
    }

    var nextRenewal: Row? {
        rows.filter { $0.renewal != nil }.min { $0.renewal! < $1.renewal! }
    }
}
