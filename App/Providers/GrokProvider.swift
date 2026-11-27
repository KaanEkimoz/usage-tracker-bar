import Foundation

/// SuperGrok credit usage via the Grok CLI proxy.
/// Ported from CodexBar: GrokAuth.swift, GrokCreditsProxyFetcher.swift, GrokPlan.swift.
/// Token sources, in order: "Sign in with xAI" (XAIOAuth), a token pasted in Settings,
/// $GROK_OAUTH_TOKEN, or ~/.grok/auth.json (`grok login`).
struct GrokProvider: UsageProvider {
    let tool = ToolID.grok
    static let billingURL = URL(string: "https://cli-chat-proxy.grok.com/v1/billing?format=credits")!

    func fetch() async throws -> ToolUsage {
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
