import Foundation

/// Subscription usage from Grok Build, with the legacy billing endpoint as a fallback.
/// Ported from CodexBar: GrokAuth.swift, GrokCreditsProxyFetcher.swift, GrokPlan.swift.
/// Token sources, in order: "Sign in with xAI" (XAIOAuth), a token pasted in Settings,
/// $GROK_OAUTH_TOKEN, or ~/.grok/auth.json (`grok login`).
struct GrokProvider: UsageProvider {
    let tool = ToolID.grok
    static let billingURL = URL(string: "https://cli-chat-proxy.grok.com/v1/billing?format=credits")!

    func fetch() async throws -> ToolUsage {
        if let quota = Self.cliUsage() { return quota }
        return try await fetchLegacyUsage()
    }

    private static func cliUsage() -> ToolUsage? {
        let paths = [Home.file(".local/bin/grok").path, Home.file(".grok/bin/grok").path,
                     "/opt/homebrew/bin/grok", "/usr/local/bin/grok"]
        guard let binary = paths.first(where: FileManager.default.isExecutableFile(atPath:)),
              let version = Shell.run(binary, ["--version"], timeout: 3),
              let major = version.split(separator: " ").dropFirst().first?.split(separator: ".").first.flatMap({ Int($0) }),
              major >= 2,
              let output = Shell.run(binary, ["usage", "--json"], timeout: 20) else { return nil }
        return parseCLIUsage(Data(output.utf8))
    }

    static func parseCLIUsage(_ data: Data) -> ToolUsage? {
        guard let report = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              report.string("status") == "ok",
              let used = report.double("usedPercent"), used.isFinite, used >= 0 else { return nil }
        let weekly = report.string("period")?.lowercased() == "weekly"
        let window = UsageWindow(label: weekly ? WindowLabel.weekly : String(localized: "Credits"),
                                 usedPercent: min(used, 100),
                                 resetsAt: DateParse.iso(report.string("resetsAt")),
                                 isWeekly: weekly)
        return ToolUsage(windows: [window], detectedPlan: report.string("plan"))
    }

    private func fetchLegacyUsage() async throws -> ToolUsage {
        let oauthToken: String?
        do {
            oauthToken = try await XAIOAuth.validAccessToken()
        } catch {
            throw ProviderError(String(localized: "Your xAI sign-in expired. Sign in again in Settings."))
        }
        guard let token = oauthToken ?? Self.token() else {
            throw ProviderError(String(localized: "No Grok sign-in. Run `grok login` or paste a token in Settings."))
        }
        var req = URLRequest(url: Self.billingURL)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("xai-grok-cli", forHTTPHeaderField: "x-xai-token-auth")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let root = try await HTTP.json(req).0 as? [String: Any] ?? [:]
        let config = root.dict("config") ?? root

        var used = config.double("creditUsagePercent")
        if used == nil, let u = config.dict("onDemandUsed")?.double("val"),
           let cap = config.dict("onDemandCap")?.double("val"), cap > 0 {
            used = u / cap * 100
        }
        let reset = DateParse.iso(config.dict("currentPeriod")?.string("end") ?? config.string("billingPeriodEnd"))
        let tier = config.string("subscriptionTier") ?? root.string("subscriptionTier")
        // proto3 drops zero values, so a missing percent is "unknown" (CodexBar treats it the same way).
        guard let used else {
            return ToolUsage(detectedPlan: tier.map(Self.prettyPlan), error: String(localized: "Grok didn't report a usage percentage"))
        }
        let windows = [UsageWindow(label: String(localized: "Credits"), usedPercent: used, resetsAt: reset)]
        return ToolUsage(windows: windows, detectedPlan: tier.map(Self.prettyPlan))
    }

    static func prettyPlan(_ raw: String) -> String {
        let lower = raw.lowercased().replacingOccurrences(of: "_", with: "")
        if lower.contains("heavy") { return "SuperGrok Heavy" }
        if lower.contains("supergrok") { return "SuperGrok" }
        return raw.capitalized
    }

    static func token() -> String? {
        if let pasted = SecretStore.get(SecretStore.grokToken) {
            return pasted.hasPrefix("Bearer ") ? String(pasted.dropFirst(7)) : pasted
        }
        if let env = ProcessInfo.processInfo.environment["GROK_OAUTH_TOKEN"], !env.isEmpty { return env }
        let home = ProcessInfo.processInfo.environment["GROK_HOME"].map { URL(fileURLWithPath: $0) } ?? Home.file(".grok")
        guard let root = Home.readJSON(home.appendingPathComponent("auth.json")) else { return nil }
        let keys = root.keys.sorted { a, b in a.hasPrefix("https://auth.x.ai::") && !b.hasPrefix("https://auth.x.ai::") }
        for key in keys where key.hasPrefix("https://auth.x.ai::") || key == "https://accounts.x.ai/sign-in" {
            guard let entry = root[key] as? [String: Any], let token = entry.string("key") else { continue }
            if let exp = DateParse.iso(entry.string("expires_at")), exp < .now { continue }
            return token
        }
        return nil
    }
}
