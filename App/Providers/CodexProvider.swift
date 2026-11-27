import Foundation

/// ChatGPT / Codex usage via ~/.codex/auth.json.
/// Ported from CodexBar: CodexOAuthCredentials.swift, CodexTokenRefresher.swift,
/// CodexOAuthUsageFetcher.swift, CodexRateWindowNormalizer.swift.
struct CodexProvider: UsageProvider {
    let tool = ToolID.codex
    static let usageURL = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    static let refreshURL = URL(string: "https://auth.openai.com/oauth/token")!
    static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"

    static var authURL: URL {
        if let home = ProcessInfo.processInfo.environment["CODEX_HOME"], !home.isEmpty {
            return URL(fileURLWithPath: home).appendingPathComponent("auth.json")
        }
        return Home.file(".codex/auth.json")
    }

    func fetch() async throws -> ToolUsage {
        guard var root = Home.readJSON(Self.authURL), var tokens = root.dict("tokens"),
              var access = tokens.string("access_token") ?? tokens.string("accessToken") else {
            throw ProviderError("Codex girişi bulunamadı. Terminalde `codex login` çalıştırın.")
        }

        if Self.needsRefresh(access: access, lastRefresh: root.string("last_refresh")),
           let refresh = tokens.string("refresh_token") ?? tokens.string("refreshToken") {
            let fresh = try await Self.refresh(refreshToken: refresh)
            for (k, v) in fresh { tokens[k] = v }
            root["tokens"] = tokens
            root["last_refresh"] = ISO8601DateFormatter().string(from: .now)
            Self.writeBack(root)
            access = tokens.string("access_token") ?? access
        }

        var accountID = tokens.string("account_id") ?? tokens.string("accountId")
        if accountID == nil, let idToken = tokens.string("id_token"), let payload = JWT.payload(idToken) {
            accountID = payload["chatgpt_account_id"] as? String
                ?? (payload["https://api.openai.com/auth"] as? [String: Any])?["chatgpt_account_id"] as? String
        }

        var req = URLRequest(url: Self.usageURL)
        req.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("UsageTracker", forHTTPHeaderField: "User-Agent")
        if let accountID { req.setValue(accountID, forHTTPHeaderField: "ChatGPT-Account-Id") }
        let (object, _) = try await HTTP.json(req)
        guard let json = object as? [String: Any] else { throw ProviderError("Codex yanıtı okunamadı") }

        var windows: [UsageWindow] = []
        if let limits = json.dict("rate_limit") {
            for slot in ["primary_window", "secondary_window"] {
                guard let w = limits.dict(slot), let used = w.double("used_percent") else { continue }
                // Identify by length, not slot (CodexRateWindowNormalizer).
                let minutes = (w.double("limit_window_seconds") ?? 0) / 60
                let label: String = switch minutes {
                case 200...400: "5 saat"
                case 9000...11000: "Haftalık"
                case 0: slot == "primary_window" ? "5 saat" : "Haftalık"
                default: minutes >= 1440 ? "\(Int(minutes / 1440)) gün" : "\(Int(minutes / 60)) saat"
                }
                windows.append(UsageWindow(label: label, usedPercent: used,
                                           resetsAt: DateParse.unixSeconds(w.double("reset_at"))))
            }
        }
        windows.sort { ($0.label == "5 saat" ? 0 : 1) < ($1.label == "5 saat" ? 0 : 1) }

        var credits: Credits?
        if let c = json.dict("credits"), (c["has_credits"] as? Bool) == true, (c["unlimited"] as? Bool) != true,
           let balance = c.double("balance") {
            credits = Credits(remaining: balance, total: nil)
        }
        if windows.isEmpty, credits == nil { throw ProviderError("Codex kullanım verisi boş geldi") }
        return ToolUsage(windows: windows, credits: credits, detectedPlan: json.string("plan_type").map(Self.prettyPlan))
    }

    static func prettyPlan(_ raw: String) -> String {
        switch raw.lowercased() {
        case "plus": "Plus"
        case "pro": "Pro"
        case "go": "Go"
        case "team": "Team"
        case "business": "Business"
        case "enterprise": "Enterprise"
        case "edu": "Edu"
        case "free": "Free"
        default: raw.capitalized
        }
    }

    /// 5 minutes before JWT exp, or if last refresh is older than 8 days.
    static func needsRefresh(access: String, lastRefresh: String?) -> Bool {
        if let exp = JWT.payload(access)?["exp"] as? Double {
            return Date(timeIntervalSince1970: exp).addingTimeInterval(-300) < .now
        }
        if let last = DateParse.iso(lastRefresh) {
            return last.addingTimeInterval(8 * 86400) < .now
        }
        return false
    }

    static func refresh(refreshToken: String) async throws -> [String: Any] {
        var req = URLRequest(url: refreshURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "scope": "openid profile email",
        ])
        do {
            let (object, _) = try await HTTP.json(req)
            var out: [String: Any] = [:]
            let json = object as? [String: Any] ?? [:]
            for key in ["access_token", "refresh_token", "id_token"] {
                if let v = json.string(key) { out[key] = v }
            }
            guard out["access_token"] != nil else { throw ProviderError("Codex token yenilenemedi") }
            return out
        } catch is HTTPStatusError {
            throw ProviderError("Codex oturumu sona erdi. Terminalde `codex login` çalıştırın.")
        }
    }

    /// Refresh tokens are single-use, so write them back for the Codex CLI.
    static func writeBack(_ root: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: authURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: authURL.path)
    }
}
