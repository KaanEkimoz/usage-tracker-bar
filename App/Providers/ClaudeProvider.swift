import Foundation

/// Claude subscription usage via the Claude Code OAuth token.
/// Ported from CodexBar: ClaudeOAuthCredentials.swift / ClaudeOAuthUsageFetcher.swift.
/// The token is treated as read-only: Claude Code owns refresh (refresh tokens rotate).
struct ClaudeProvider: UsageProvider {
    let tool = ToolID.claude
    static let keychainService = "Claude Code-credentials"
    static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    static let betaHeader = "oauth-2025-04-20"

    struct Credentials {
        var accessToken: String
        var expiresAt: Date?
        var plan: String?
    }

    func fetch() async throws -> ToolUsage {
        guard var creds = Self.loadCredentials() else {
            throw ProviderError(String(localized: "No Claude Code sign-in found. Sign in with `claude` in Terminal."))
        }
        if let exp = creds.expiresAt, exp.addingTimeInterval(-60) < .now {
            // Claude Code owns the refresh chain (refresh tokens rotate), so let the CLI refresh
            // it: `claude auth status` renews an expired token and writes it back to the Keychain.
            // Same delegated-refresh idea as CodexBar's ClaudeOAuthDelegatedRefreshCoordinator.
            if let cli = Self.claudeBinary() {
                _ = Shell.run(cli, ["auth", "status", "--json"], timeout: 20)
                if let fresh = Self.loadCredentials() { creds = fresh }
            }
            if let exp = creds.expiresAt, exp < .now {
                throw ProviderError(String(localized: "Claude token expired. Open Claude Code once and it will refresh it."))
            }
        }

        var json: [String: Any]
        do {
            json = try await request(token: creds.accessToken, userAgent: "claude-cli/2.1.0 (external, cli)")
        } catch let error as HTTPStatusError where error.status == 400 || (error.status == 403 && !error.body.contains("user:profile")) {
            json = try await request(token: creds.accessToken, userAgent: "claude-code/2.1.0")
        }

        var windows: [UsageWindow] = []
        let names: [(String, String)] = [
            ("five_hour", WindowLabel.fiveHour),
            ("seven_day", WindowLabel.weekly),
            ("seven_day_opus", WindowLabel.weekly("Opus")),
            ("seven_day_sonnet", WindowLabel.weekly("Sonnet")),
        ]
        for (key, label) in names {
            guard let w = json.dict(key), let used = w.double("utilization") else { continue }
            windows.append(UsageWindow(label: label, usedPercent: used, resetsAt: DateParse.iso(w.string("resets_at")),
                                       isWeekly: key.hasPrefix("seven_day")))
        }
        if windows.isEmpty { throw ProviderError(String(localized: "Claude returned no usage data")) }
        return ToolUsage(windows: windows, detectedPlan: creds.plan)
    }

    private func request(token: String, userAgent: String) async throws -> [String: Any] {
        var req = URLRequest(url: Self.usageURL)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.betaHeader, forHTTPHeaderField: "anthropic-beta")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (object, _) = try await HTTP.json(req)
        return object as? [String: Any] ?? [:]
    }

    static func loadCredentials() -> Credentials? {
        // `/usr/bin/security` is on the item's ACL (Claude Code writes it with that tool),
        // so this avoids a Keychain prompt.
        var raw = Shell.run("/usr/bin/security", ["find-generic-password", "-s", keychainService, "-w"])
        if raw == nil {
            let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
                ?? Home.file(".claude")
            raw = try? String(contentsOf: dir.appendingPathComponent(".credentials.json"), encoding: .utf8)
        }
        guard let raw, let data = raw.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let oauth = root.dict("claudeAiOauth"),
              let token = oauth.string("accessToken") else { return nil }
        let plan = oauth.string("subscriptionType") ?? oauth.string("rateLimitTier")
        return Credentials(
            accessToken: token,
            expiresAt: oauth.double("expiresAt").map { Date(timeIntervalSince1970: $0 / 1000) },
            plan: plan.map(Self.prettyPlan))
    }

    /// The `claude` CLI, if installed (the app doesn't inherit a login shell PATH).
    static func claudeBinary() -> String? {
        let env = ProcessInfo.processInfo.environment
        var candidates = (env["PATH"] ?? "").split(separator: ":").map { "\($0)/claude" }
        candidates += ["/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                       Home.file(".local/bin/claude").path, Home.file(".claude/local/claude").path,
                       Home.file(".npm-global/bin/claude").path]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func prettyPlan(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("max") {
            if lower.contains("20") { return "Max 20x" }
            if lower.contains("5") { return "Max 5x" }
            return "Max"
        }
        if lower.contains("pro") { return "Pro" }
        if lower.contains("team") { return "Team" }
        if lower.contains("enterprise") { return "Enterprise" }
        return raw.capitalized
    }
}
