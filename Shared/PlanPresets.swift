import Foundation

/// A vendor plan the user can pick in Settings to fill plan name, price and credits in one go.
/// Prices are list prices at the time of writing (see `PlanPresets.asOf`); the user can edit them.
struct PlanPreset: Identifiable, Hashable, Sendable {
    var name: String
    var price: Double
    var currency: Currency
    var period: BillingPeriod = .monthly
    /// Monthly credits/characters for credit-based tools (fills "Monthly credits").
    var monthlyCredits: Double?
    /// Where the price comes from when it isn't the vendor's own web price, e.g. "App Store TR".
    var note: String?
    var id: String { "\(name)-\(currency.rawValue)-\(period.rawValue)-\(note ?? "")" }
}

enum PlanPresets {
    /// When the prices below were checked.
    static let asOf = "2026-11"

    static func presets(for tool: ToolID) -> [PlanPreset] {
        table[tool] ?? []
    }

    // Sources (checked 2026-11-28): vendors' own pricing pages for USD/TRY web prices;
    // Turkish App Store / Google Play prices from Turkish tech press (no vendor publishes an
    // official TRY web price except Meshy). Black Friday / first-month promos are excluded.
    private static let appStoreTR = "App Store TR"
    private static let googlePlayTR = "Google Play TR"
    private static var unverified: String { String(localized: "unverified") }
    private static var includedWithGemini: String { String(localized: "included with your Google AI plan") }

    static var table: [ToolID: [PlanPreset]] {
        [
            // claude.com/pricing — Max 5x/20x were renamed Max/Ultra on 2026-10-30.
            .claude: [
                .init(name: "Pro", price: 20, currency: .USD),
                .init(name: "Max", price: 100, currency: .USD),
                .init(name: "Ultra", price: 200, currency: .USD),
                .init(name: "Pro", price: 999.99, currency: .TRY, note: appStoreTR),
                .init(name: "Max", price: 6999.99, currency: .TRY, note: appStoreTR),
                .init(name: "Ultra", price: 12999.99, currency: .TRY, note: appStoreTR),
            ],
            // help.openai.com (Pro tiers); TR App Store prices from Teknoblog, Sep 2026.
            .codex: [
                .init(name: "Go", price: 8, currency: .USD),
                .init(name: "Plus", price: 20, currency: .USD),
                .init(name: "Pro 100", price: 100, currency: .USD),
                .init(name: "Pro 200", price: 200, currency: .USD),
                .init(name: "Pro 500", price: 500, currency: .USD),
                .init(name: "Go", price: 249.99, currency: .TRY, note: appStoreTR),
                .init(name: "Plus", price: 999.99, currency: .TRY, note: appStoreTR),
                .init(name: "Pro 100", price: 5299.99, currency: .TRY, note: appStoreTR),
                .init(name: "Pro 200", price: 9999.99, currency: .TRY, note: appStoreTR),
                .init(name: "Pro 500", price: 26499, currency: .TRY, note: appStoreTR),
            ],
            // github.com/features/copilot/plans — monthly AI credits (1 credit = $0.01) come with the plan.
            .copilot: [
                .init(name: "Free", price: 0, currency: .USD),
                .init(name: "Student", price: 0, currency: .USD),
                .init(name: "Pro", price: 10, currency: .USD),
                .init(name: "Pro+", price: 39, currency: .USD),
                .init(name: "Max", price: 100, currency: .USD),
                .init(name: "Business", price: 19, currency: .USD),
                .init(name: "Enterprise", price: 39, currency: .USD),
            ],
            // one.google.com/about/google-ai-plans; TR prices from Turkish press (Aug/Nov 2026).
            .gemini: [
                .init(name: "Google AI Plus", price: 7.99, currency: .USD),
                .init(name: "Google AI Pro", price: 19.99, currency: .USD),
                .init(name: "Google AI Ultra", price: 99.99, currency: .USD),
                .init(name: "Google AI Plus", price: 359.99, currency: .TRY, note: googlePlayTR),
                .init(name: "Google AI Pro", price: 1519.99, currency: .TRY, note: googlePlayTR),
                .init(name: "Google AI Ultra", price: 4749.99, currency: .TRY, note: googlePlayTR),
            ],
            // antigravity.google/pricing — no standalone consumer price; higher limits come
            // with Google AI Pro/Ultra, so it's 0 here to avoid counting Gemini twice.
            .antigravity: [
                .init(name: "Individual", price: 0, currency: .USD),
                .init(name: "Google AI Pro", price: 0, currency: .USD, note: includedWithGemini),
                .init(name: "Google AI Ultra", price: 0, currency: .USD, note: includedWithGemini),
            ],
            // x.ai pages were unreachable; "The X Subscription" tiers per third-party reports (Oct 2026).
            .grok: [
                .init(name: "Plus", price: 8, currency: .USD, note: unverified),
                .init(name: "Premium", price: 30, currency: .USD, note: unverified),
                .init(name: "Super", price: 100, currency: .USD, note: unverified),
                .init(name: "Ultra", price: 200, currency: .USD, note: unverified),
            ],
            // elevenlabs.io/pricing — credits per month.
            .elevenlabs: [
                .init(name: "Starter", price: 6, currency: .USD, monthlyCredits: 30_000),
                .init(name: "Creator", price: 22, currency: .USD, monthlyCredits: 121_000),
                .init(name: "Pro", price: 99, currency: .USD, monthlyCredits: 600_000),
                .init(name: "Scale", price: 299, currency: .USD, monthlyCredits: 1_800_000),
                .init(name: "Business", price: 990, currency: .USD, monthlyCredits: 6_000_000),
            ],
            // higgsfield.ai/pricing — credits per month.
            .higgsfield: [
                .init(name: "Starter", price: 19, currency: .USD, monthlyCredits: 270),
                .init(name: "Plus", price: 59, currency: .USD, monthlyCredits: 1200),
                .init(name: "Ultra 3000", price: 129, currency: .USD, monthlyCredits: 3000),
                .init(name: "Ultra 6000", price: 250, currency: .USD, monthlyCredits: 6000),
                .init(name: "Ultra 9000", price: 375, currency: .USD, monthlyCredits: 9000),
            ],
            // support.google.com/flow/answer/16526234 — Flow credits come with Google AI plans
            // (paid under Gemini), so price is 0 to avoid counting it twice. Credits don't roll over.
            .flow: [
                .init(name: "Google AI Pro", price: 0, currency: .USD, monthlyCredits: 1000, note: includedWithGemini),
                .init(name: "Google AI Ultra $100", price: 0, currency: .USD, monthlyCredits: 10_000, note: includedWithGemini),
                .init(name: "Google AI Ultra $200", price: 0, currency: .USD, monthlyCredits: 25_000, note: includedWithGemini),
            ],
            // meshy.ai/pricing (served in TRY for Turkey) — credits per month.
            .meshy: [
                .init(name: "Starter", price: 440, currency: .TRY, monthlyCredits: 250),
                .init(name: "Pro", price: 879, currency: .TRY, monthlyCredits: 1000),
                .init(name: "Premium", price: 1758, currency: .TRY, monthlyCredits: 3000),
                .init(name: "Studio", price: 3080, currency: .TRY, monthlyCredits: 5500),
            ],
        ]
    }
}
