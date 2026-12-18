import AppKit
import Foundation

/// GitHub Copilot monthly quota (premium requests / AI credits).
/// Ported from CodexBar: CopilotUsageFetcher.swift, CopilotUsageModels.swift, CopilotDeviceFlow.swift.
/// Token sources, in order: "Sign in with GitHub" (device flow, Keychain), the GitHub CLI
/// (`gh auth token`), then $GH_TOKEN / $GITHUB_TOKEN.
struct CopilotProvider: UsageProvider {
    let tool = ToolID.copilot
    static let usageURL = URL(string: "https://api.github.com/copilot_internal/user")!

    func fetch() async throws -> ToolUsage {
        guard let token = Self.token() else {
            throw ProviderError(String(localized: "No GitHub sign-in. Sign in with GitHub in Settings, or run `gh auth login`."))
        }
        var req = URLRequest(url: Self.usageURL)
        // The GitHub OAuth token goes straight to this endpoint (not a Copilot session token).
        req.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("vscode/1.96.2", forHTTPHeaderField: "Editor-Version")
        req.setValue("copilot-chat/0.26.7", forHTTPHeaderField: "Editor-Plugin-Version")
        req.setValue("GitHubCopilotChat/0.26.7", forHTTPHeaderField: "User-Agent")
        req.setValue("2025-04-01", forHTTPHeaderField: "X-Github-Api-Version")
        let root: [String: Any]
        do {
            root = try await HTTP.json(req).0 as? [String: Any] ?? [:]
        } catch let e as HTTPStatusError where e.status == 404 {
            throw ProviderError(String(localized: "This GitHub account has no Copilot subscription."))
        }
        if root.string("access_type_sku") == "subscription_ended" {
            throw ProviderError(String(localized: "Copilot subscription ended"))
        }

        let reset = DateParse.iso(root.string("quota_reset_date_utc"))
            ?? root.string("quota_reset_date").flatMap(Self.day)
        let snapshots = root.dict("quota_snapshots") ?? [:]
        var windows: [UsageWindow] = []
        let lanes = [("premium_interactions", String(localized: "Premium")),
                     ("chat", String(localized: "Chat")),
                     ("completions", String(localized: "Completions"))]
        for (key, label) in lanes {
            guard let s = snapshots.dict(key), let used = Self.usedPercent(s) else { continue }
            let quotaLabel = key == "premium_interactions" && (s["token_based_billing"] as? Bool) == true
                ? String(localized: "AI Credits") : label
            let quotaReset = DateParse.iso(s.string("quota_reset_at"))
                ?? DateParse.unixSeconds(s.double("quota_reset_at")) ?? reset
            windows.append(UsageWindow(label: quotaLabel, usedPercent: used, resetsAt: quotaReset))
        }
        let plan = Self.planName(sku: root.string("access_type_sku"), plan: root.string("copilot_plan"))
        if windows.isEmpty {
            // Unlimited or token-billed seats have no metered window; show the plan without fake usage.
            return ToolUsage(detectedPlan: plan, error: String(localized: "Copilot reports no metered quota for this plan"))
        }
        return ToolUsage(windows: windows, detectedPlan: plan)
    }

    /// Used percent for one quota snapshot, or nil when it isn't metered (unlimited / placeholder).
    static func usedPercent(_ s: [String: Any]) -> Double? {
        if (s["unlimited"] as? Bool) == true { return nil }
        let entitlement = s.double("entitlement")
        let remaining = s.double("remaining") ?? s.double("quota_remaining")
        // Zero entitlement and zero remaining carries no signal (CodexBar: isPlaceholder).
        if entitlement == 0, remaining == 0 { return nil }
        if let left = s.double("percent_remaining") { return max(0, 100 - left) }
        if let entitlement, entitlement > 0, let remaining { return max(0, 100 - remaining / entitlement * 100) }
        return nil
    }

    static func planName(sku: String?, plan: String?) -> String? {
        let sku = sku?.lowercased() ?? ""
        if sku.contains("educational") { return "Student" }
        if sku.contains("free_limited") { return "Free" }
        switch plan?.lowercased() {
        case "individual": return "Pro"
        case "individual_pro": return "Pro+"
        case "individual_max": return "Max"
        case "business": return "Business"
        case "enterprise": return "Enterprise"
        case let other?: return other.replacingOccurrences(of: "_", with: " ").capitalized
        case nil: return nil
        }
    }

    private static func day(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    // MARK: Token

    static func token() -> String? {
        if let signedIn = SecretStore.get(SecretStore.copilotToken) { return signedIn }
        if let gh = ghToken() { return gh }
        let env = ProcessInfo.processInfo.environment
        return [env["GH_TOKEN"], env["GITHUB_TOKEN"]].compactMap { $0 }.first { !$0.isEmpty }
    }

    /// The GitHub CLI's token (`gh auth token`), if gh is installed and signed in.
    static func ghToken() -> String? {
        guard let gh = Shell.githubCLIPath,
              let out = Shell.run(gh, ["auth", "token", "--hostname", "github.com"]) else { return nil }
        let token = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }
}

/// "Sign in with GitHub" via the OAuth device flow (the code is entered on github.com/login/device).
/// Uses the VS Code public client ID, as CodexBar does; implemented here, not copied.
@MainActor
enum GitHubDeviceFlow {
    static let clientID = "Iv1.b507a08c87ecfe98"

    struct DeviceCode { let deviceCode: String; let userCode: String; let verificationURL: URL; let interval: Int; let expiresIn: Int }

    static var isSignedIn: Bool { SecretStore.get(SecretStore.copilotToken) != nil }
    static func signOut() { SecretStore.set(nil, for: SecretStore.copilotToken) }

    static func requestCode() async throws -> DeviceCode {
        let json = try await post("https://github.com/login/device/code", ["client_id": clientID, "scope": "read:user"])
        guard let device = json.string("device_code"), let user = json.string("user_code"),
              let url = URL(string: json.string("verification_uri") ?? "https://github.com/login/device") else {
            throw ProviderError(String(localized: "GitHub didn't return a sign-in code."))
        }
        return DeviceCode(deviceCode: device, userCode: user, verificationURL: url,
                          interval: Int(json.double("interval") ?? 5), expiresIn: Int(json.double("expires_in") ?? 900))
    }

    /// Polls until the user approves the code, then stores the token in the Keychain.
    static func waitForToken(_ code: DeviceCode) async throws {
        var interval = max(1, code.interval)
        let deadline = Date.now.addingTimeInterval(TimeInterval(code.expiresIn))
        while Date.now < deadline {
            try await Task.sleep(for: .seconds(interval))
            let json = try await post("https://github.com/login/oauth/access_token", [
                "client_id": clientID, "device_code": code.deviceCode,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            ])
            if let token = json.string("access_token") {
                SecretStore.set(token, for: SecretStore.copilotToken)
                return
            }
            switch json.string("error") {
            case "authorization_pending": continue
            case "slow_down": interval += 5
            case "access_denied": throw ProviderError(String(localized: "Sign-in was cancelled."))
            case "expired_token": throw ProviderError(String(localized: "The code expired. Try again."))
            case let e?: throw ProviderError(json.string("error_description") ?? e)
            case nil: throw ProviderError(String(localized: "GitHub didn't return a token."))
            }
        }
        throw ProviderError(String(localized: "The code expired. Try again."))
    }

    private static func post(_ url: String, _ form: [String: String]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var comps = URLComponents()
        comps.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
        return try await HTTP.json(req).0 as? [String: Any] ?? [:]
    }
}
