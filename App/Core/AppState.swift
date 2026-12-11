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
    var usdTry: Double { didSet { defaults.set(usdTry, forKey: Keys.usdTry) } }
    var usdTryUpdatedAt: Date?
    var manualUsdTry: Double? { didSet { defaults.set(manualUsdTry, forKey: Keys.manualUsdTry) } }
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
        usdTry = store.object(forKey: Keys.usdTry) as? Double ?? 0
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
    var effectiveUsdTry: Double { manualUsdTry ?? usdTry }

    /// The tool whose tightest limit is most used (drives the menu bar icon).
    var mostUsed: (tool: ToolID, used: Double)? {
        enabledTools
            .compactMap { t in displayUsage(t)?.primaryUsedPercent.map { (tool: t, used: $0) } }
            .max { $0.used < $1.used }
    }

    var totalMonthlyTRY: Double {
        enabledTools.reduce(0) { $0 + (subscriptions[$1]?.monthlyCostTRY(usdTry: effectiveUsdTry) ?? 0) }
    }

    func binding(_ tool: ToolID) -> Subscription { subscriptions[tool] ?? Subscription() }

    func update(_ tool: ToolID, _ change: (inout Subscription) -> Void) {
        var sub = subscriptions[tool] ?? Subscription()
        change(&sub)
        subscriptions[tool] = sub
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
                return UsageWindow(label: w.label, usedPercent: 0, resetsAt: nil)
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
    }

    func refresh(_ tool: ToolID) async {
        guard let provider = Self.providers[tool] else { return }
        refreshing.insert(tool)
        defer { refreshing.remove(tool) }
        do {
            var result = try await provider.fetch()
            result.fetchedAt = .now
            usage[tool] = result
        } catch {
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
        if let rate = await ExchangeRate.fetchUSDTRY() {
            usdTry = rate
            usdTryUpdatedAt = .now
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
            return .init(tool: tool, plan: sub.plan, monthlyCostTRY: sub.monthlyCostTRY(usdTry: effectiveUsdTry),
                         price: sub.price, currency: sub.currency, period: sub.period,
                         renewal: sub.upcomingRenewal(), usage: displayUsage(tool))
        }
        SharedStore.write(DashboardSnapshot(rows: rows, totalMonthlyTRY: totalMonthlyTRY,
                                            usdTry: effectiveUsdTry, generatedAt: .now))
        WidgetCenter.shared.reloadAllTimelines()
    }

    func scheduleReminders() {
        let items = enabledTools.compactMap { tool -> (ToolID, Date, Subscription)? in
            let sub = binding(tool)
            guard sub.price > 0, let date = sub.upcomingRenewal() else { return nil }
            return (tool, date, sub)
        }
        Notifications.schedule(items, daysBefore: reminderDays, usdTry: effectiveUsdTry)
    }
}
