import AppKit
import Foundation
import Observation
import ServiceManagement
import WidgetKit

/// Central state: subscriptions (user input), fetched usage, FX rate.
@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    var subscriptions: [ToolID: Subscription] { didSet { persistSubscriptions() } }
    var usage: [ToolID: ToolUsage] = [:]
    var refreshing: Set<ToolID> = []
    private(set) var isRefreshingAll = false
    private(set) var exchangeRates: ExchangeRates {
        didSet { defaults.set(exchangeRates.perUSD, forKey: Keys.exchangeRates) }
    }
    var secondaryCurrency: Currency {
        didSet {
            defaults.set(secondaryCurrency.rawValue, forKey: Keys.secondaryCurrency)
            scheduleReminders()
            publish()
        }
    }
    var manualUsdTry: Double? {
        didSet {
            defaults.set(manualUsdTry, forKey: Keys.manualUsdTry)
            scheduleReminders()
            publish()
        }
    }
    var showWeeklySummary = UserDefaults.standard.object(forKey: "showWeeklySummary") as? Bool ?? true {
        didSet { defaults.set(showWeeklySummary, forKey: "showWeeklySummary") }
    }
    var weeklyReminders = UserDefaults.standard.object(forKey: "weeklyReminders") as? Bool ?? true {
        didSet { defaults.set(weeklyReminders, forKey: "weeklyReminders") }
    }
    var reminderDays: Int { didSet { defaults.set(reminderDays, forKey: Keys.reminderDays); scheduleReminders() } }
    /// User-chosen display order (Settings sidebar); drives the panel and the widget.
    var toolOrder: [ToolID] {
        didSet {
            defaults.set(toolOrder.map(\.rawValue), forKey: Keys.toolOrder)
            publish()
        }
    }
    var lastRefresh: Date?
    private(set) var loginItemStatus = SMAppService.mainApp.status
    var opensAtLogin: Bool { loginItemStatus == .enabled }
    /// Tool the Settings window should open to (set by the panel).
    var settingsFocus: ToolID?

    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private enum Keys {
        static let subscriptions = "subscriptions.v1"
        static let usage = "usage.v1"
        static let usdTry = "fx.usdTry"
        static let exchangeRates = "fx.perUSD"
        static let secondaryCurrency = "fx.secondaryCurrency"
        static let manualUsdTry = "fx.manualUsdTry"
        static let reminderDays = "reminderDays"
        static let toolOrder = "toolOrder.v1"
    }

    static let providers: [ToolID: any UsageProvider] = [
        .claude: ClaudeProvider(), .codex: CodexProvider(), .copilot: CopilotProvider(), .gemini: GeminiProvider(),
        .antigravity: AntigravityProvider(), .grok: GrokProvider(), .elevenlabs: ElevenLabsProvider(),
        .meshy: MeshyProvider(),
    ]

    private init() {
        let store = UserDefaults.standard
        var subs: [ToolID: Subscription] = [:]
        if let data = store.data(forKey: Keys.subscriptions),
           let saved = try? JSONDecoder().decode([ToolID: Subscription].self, from: data) {
            subs = saved
        }
        for tool in ToolID.allCases where subs[tool] == nil {
            var sub = Subscription()
            if !tool.supportsAutoFetch { sub.usageMode = .manual }
            subs[tool] = sub
        }
        subscriptions = subs
        var savedRates = store.dictionary(forKey: Keys.exchangeRates) as? [String: Double] ?? [:]
        if savedRates["TRY"] == nil, let legacyRate = store.object(forKey: Keys.usdTry) as? Double, legacyRate > 0 {
            savedRates["TRY"] = legacyRate
        }
        exchangeRates = ExchangeRates(perUSD: savedRates)
        let savedCurrency = store.string(forKey: Keys.secondaryCurrency).flatMap(Currency.init(rawValue:))
        secondaryCurrency = savedCurrency.flatMap { Currency.secondaryChoices.contains($0) ? $0 : nil } ?? .TRY
        manualUsdTry = store.object(forKey: Keys.manualUsdTry) as? Double
        reminderDays = store.object(forKey: Keys.reminderDays) as? Int ?? 3
        // Saved order first; tools added in later versions go to the end.
        let saved = (store.stringArray(forKey: Keys.toolOrder) ?? []).compactMap(ToolID.init(rawValue:))
        toolOrder = saved + ToolID.allCases.filter { !saved.contains($0) }
        if let data = store.data(forKey: Keys.usage),
           let saved = try? SharedStore.decoder.decode([ToolID: ToolUsage].self, from: data) {
            usage = saved
        }
    }

    // MARK: Derived

    var enabledTools: [ToolID] { toolOrder.filter { subscriptions[$0]?.enabled == true } }

    func moveTools(from source: IndexSet, to destination: Int) {
        toolOrder.move(fromOffsets: source, toOffset: destination)
    }

    /// Keyboard/menu alternative to dragging.
    func move(_ tool: ToolID, by offset: Int) {
        guard let i = toolOrder.firstIndex(of: tool) else { return }
        let j = i + offset
        guard toolOrder.indices.contains(j) else { return }
        toolOrder.swapAt(i, j)
    }
    var effectiveRates: ExchangeRates {
        var rates = exchangeRates
        if let manualUsdTry, manualUsdTry.isFinite, manualUsdTry > 0 { rates.perUSD["TRY"] = manualUsdTry }
        return rates
    }

    var primaryWeeklyUsage: (tool: ToolID, used: Double?)? {
        guard let tool = enabledTools.first else { return nil }
        let window = usage[tool]?.weeklyWindow
        let current = binding(tool).usageMode == .automatic && (window?.resetsAt ?? .distantFuture) > .now
        return (tool, current ? window.map { min(100, max(0, $0.usedPercent)) } : nil)
    }

    /// The tool whose tightest limit is most used.
    var mostUsed: (tool: ToolID, used: Double)? {
        enabledTools
            .compactMap { t in displayUsage(t)?.primaryUsedPercent.map { (tool: t, used: $0) } }
            .max { $0.used < $1.used }
    }

    var monthlyTotal: DisplayCost {
        let amounts = CurrencyAmount.forMonthlyTotal(enabledTools.map { tool in
            let subscription = binding(tool)
            return (tool, subscription.plan, subscription.monthlyAmount)
        })
        return effectiveRates.total(for: amounts, secondary: secondaryCurrency)
    }

    func binding(_ tool: ToolID) -> Subscription { subscriptions[tool] ?? Subscription() }

    func update(_ tool: ToolID, _ change: (inout Subscription) -> Void) {
        var sub = subscriptions[tool] ?? Subscription()
        change(&sub)
        subscriptions[tool] = sub
    }

    func changeGeminiUsageSource(useWeb: Bool) {
        usage[.gemini] = nil
        update(.gemini) { $0.useGeminiWebUsage = useWeb }
        Task { await refresh(.gemini); publish() }
    }

    /// Effective usage for display: manual entry wins in manual mode.
    func displayUsage(_ tool: ToolID) -> ToolUsage? {
        let sub = binding(tool)
        if sub.usageMode == .manual || !tool.supportsAutoFetch {
            var u = ToolUsage(isManual: true)
            u.fetchedAt = sub.manualUpdatedAt ?? .distantPast
            if let remaining = sub.manualCreditsRemaining {
                u.credits = Credits(remaining: remaining, total: sub.manualCreditsTotal)
            } else if let used = sub.manualUsedPercent {
                u.windows = [UsageWindow(label: String(localized: "Usage"), usedPercent: used, resetsAt: nil)]
            } else {
                return nil
            }
            return u
        }
        // APIs that only report a balance (Meshy) get their total from the user's plan setting.
        var u = usage[tool]
        if u?.credits != nil, u?.credits?.total == nil, let total = sub.manualCreditsTotal, total > 0 {
            u?.credits?.total = total
        }
        // A window whose reset time has passed has started over; don't show its old number
        // while the next fetch is pending or failing.
        if let windows = u?.windows {
            u?.windows = windows.map { w in
                guard let reset = w.resetsAt, reset < .now else { return w }
                var resetWindow = w
                resetWindow.usedPercent = 0
                resetWindow.resetsAt = nil
                return resetWindow
            }
        }
        return u
    }

    // MARK: Lifecycle

    func refreshLoginItemStatus() {
        loginItemStatus = SMAppService.mainApp.status
    }

    func setOpensAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        defer { refreshLoginItemStatus() }
        do {
            if enabled {
                if service.status == .notRegistered || service.status == .notFound {
                    try service.register()
                }
                if service.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                }
            } else if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }

    func start() {
        Notifications.requestAuthorization()
        Task { await refreshAll() }
        timer = Timer.scheduledTimer(withTimeInterval: 5 * 60, repeats: true) { _ in
            Task { @MainActor in await AppState.shared.refreshAll() }
        }
        scheduleReminders()
    }

    func refreshAll() async {
        guard !isRefreshingAll else { return }
        isRefreshingAll = true
        defer { isRefreshingAll = false }
        async let fx: Void = refreshRate()
        await withTaskGroup(of: Void.self) { group in
            for tool in enabledTools where binding(tool).usageMode == .automatic && tool.supportsAutoFetch {
                group.addTask { await self.refresh(tool) }
            }
        }
        await fx
        lastRefresh = .now
        publish()
        if weeklyReminders {
            let candidates = enabledTools.compactMap { tool -> (ToolID, UsageWindow)? in
                guard let result = displayUsage(tool), result.error == nil,
                      result.fetchedAt > .now.addingTimeInterval(-30 * 60),
                      let window = result.weeklyWindow else { return nil }
                return (tool, window)
            }
            await Notifications.remindAboutWeeklyQuota(candidates)
        }
    }

    func refresh(_ tool: ToolID) async {
        guard let provider = Self.providers[tool] else { return }
        let usesWeb = binding(tool).useGeminiWebUsage == true
        refreshing.insert(tool)
        defer { refreshing.remove(tool) }
        do {
            let fetcher: any UsageProvider = tool == .gemini && usesWeb ? GeminiWebProvider() : provider
            var result = try await fetcher.fetch()
            guard usesWeb == (binding(tool).useGeminiWebUsage == true) else { return }
            result.fetchedAt = .now
            usage[tool] = result
        } catch {
            guard usesWeb == (binding(tool).useGeminiWebUsage == true) else { return }
            // Keep the last good numbers, attach the error.
            var stale = usage[tool] ?? ToolUsage(fetchedAt: .distantPast)
            stale.error = error.localizedDescription
            usage[tool] = stale
        }
        // Fill the plan from the provider when the user hasn't typed one.
        if let plan = usage[tool]?.detectedPlan, binding(tool).plan.isEmpty {
            update(tool) { $0.plan = plan }
        }
    }

    func refreshRate() async {
        if let rates = await ExchangeRate.fetch() {
            exchangeRates.perUSD.merge(rates.perUSD) { _, current in current }
        }
    }

    // MARK: Persistence

    private func persistSubscriptions() {
        if let data = try? JSONEncoder().encode(subscriptions) { defaults.set(data, forKey: Keys.subscriptions) }
        scheduleReminders()
        publish()
    }

    /// Writes the snapshot for the widget and reloads its timelines.
    func publish() {
        if let data = try? SharedStore.encoder.encode(usage) { defaults.set(data, forKey: Keys.usage) }
        let rows = enabledTools.map { tool -> DashboardSnapshot.Row in
            let sub = binding(tool)
            return .init(tool: tool, plan: sub.plan,
                         price: sub.price, currency: sub.currency, period: sub.period,
                         renewal: sub.upcomingRenewal(), usage: displayUsage(tool))
        }
        SharedStore.write(DashboardSnapshot(rows: rows, exchangeRates: effectiveRates,
                                            secondaryCurrency: secondaryCurrency, generatedAt: .now))
        WidgetCenter.shared.reloadAllTimelines()
    }

    func scheduleReminders() {
        let items = enabledTools.compactMap { tool -> (ToolID, Date, Subscription)? in
            let sub = binding(tool)
            guard sub.price > 0, let date = sub.upcomingRenewal() else { return nil }
            return (tool, date, sub)
        }
        Notifications.schedule(items, daysBefore: reminderDays, rates: effectiveRates, secondaryCurrency: secondaryCurrency)
    }
}
