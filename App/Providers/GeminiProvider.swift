import Foundation

/// Gemini quota via the Gemini CLI OAuth login (~/.gemini/oauth_creds.json).
/// Ported from CodexBar: GeminiStatusProbe.swift.
/// Since mid-2026 consumer accounts are rejected by the Code Assist API; those users
/// get a clear message and can switch the card to manual entry.
struct GeminiProvider: UsageProvider {
    let tool = ToolID.gemini
    static let quotaURL = URL(string: "https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuota")!
    static let loadURL = URL(string: "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist")!
    static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
    static var credsURL: URL { Home.file(".gemini/oauth_creds.json") }

    func fetch() async throws -> ToolUsage {
        guard var creds = Home.readJSON(Self.credsURL) else {
            throw ProviderError(String(localized: "No Gemini CLI sign-in. You can enter usage manually."))
        }
        var token = creds.string("access_token")
        let expiry = creds.double("expiry_date").map { Date(timeIntervalSince1970: $0 / 1000) }
        if token == nil || (expiry ?? .distantFuture) < .now {
            guard let refresh = creds.string("refresh_token") else { throw ProviderError(String(localized: "No Gemini token")) }
            guard let client = Self.oauthClient() else {
                throw ProviderError(String(localized: "Gemini token expired. Run `gemini` once."))
            }
            let fresh = try await Self.refresh(refresh, client: client)
            token = fresh.token
            creds["access_token"] = fresh.token
            creds["expiry_date"] = (Date.now.timeIntervalSince1970 + fresh.expiresIn) * 1000
            if let data = try? JSONSerialization.data(withJSONObject: creds, options: .prettyPrinted) {
                try? data.write(to: Self.credsURL, options: .atomic)
            }
        }
        guard let token else { throw ProviderError(String(localized: "No Gemini token")) }

        // 1) tier + project
        var load = URLRequest(url: Self.loadURL)
        load.httpMethod = "POST"
        load.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        load.setValue("application/json", forHTTPHeaderField: "Content-Type")
        load.httpBody = #"{"metadata":{"ideType":"GEMINI_CLI","pluginType":"GEMINI"}}"#.data(using: .utf8)
        let loadJSON = (try? await HTTP.json(load).0) as? [String: Any] ?? [:]

        var project: String?
        if let p = loadJSON["cloudaicompanionProject"] as? String { project = p }
        if let p = loadJSON["cloudaicompanionProject"] as? [String: Any] { project = p.string("id") ?? p.string("projectId") }
        let plan = Self.planLabel(loadJSON, idToken: creds.string("id_token"))
        if loadJSON.dict("currentTier") == nil, loadJSON.dict("paidTier") == nil, loadJSON["ineligibleTiers"] != nil {
            throw ProviderError(String(localized: "Google no longer reports a Gemini CLI quota for this account. Enter it manually."))
        }

        // 2) quota
        var quota = URLRequest(url: Self.quotaURL)
        quota.httpMethod = "POST"
        quota.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        quota.setValue("application/json", forHTTPHeaderField: "Content-Type")
        quota.httpBody = try JSONSerialization.data(withJSONObject: project.map { ["project": $0] } ?? [:])
        let json: [String: Any]
        do {
            json = try await HTTP.json(quota).0 as? [String: Any] ?? [:]
        } catch let e as HTTPStatusError where e.status == 403 {
            throw ProviderError(String(localized: "No Gemini quota on this account (subscription required). Enter it manually."))
        }

        // Lowest remaining fraction per tier (Pro / Flash / Flash-Lite), 24h windows.
        var best: [String: (Double, Date?)] = [:]
        for bucket in json.array("buckets") ?? [] {
            guard let fraction = bucket.double("remainingFraction") else { continue }
            let model = (bucket.string("modelId") ?? "").lowercased()
            let group: String
            if model.contains("flash-lite") || model.contains("flash_lite") { group = "Flash-Lite" }
            else if model.contains("flash") { group = "Flash" }
            else if model.contains("pro") { group = "Pro" }
            else { continue }
            if best[group] == nil || fraction < best[group]!.0 {
                best[group] = (fraction, DateParse.iso(bucket.string("resetTime")))
            }
        }
        let windows = ["Pro", "Flash", "Flash-Lite"].compactMap { name -> UsageWindow? in
            guard let (fraction, reset) = best[name] else { return nil }
            return UsageWindow(label: WindowLabel.daily(name), usedPercent: (1 - fraction) * 100, resetsAt: reset)
        }
        if windows.isEmpty { throw ProviderError(String(localized: "Gemini returned no quota data")) }
        return ToolUsage(windows: windows, detectedPlan: plan)
    }

    static func planLabel(_ load: [String: Any], idToken: String?) -> String? {
        if let name = load.dict("paidTier")?.string("name") { return name }
        let hd = idToken.flatMap { JWT.payload($0)?["hd"] as? String }
        switch load.dict("currentTier")?.string("id") {
        case "standard-tier": return "Paid"
        case "free-tier": return hd != nil ? "Workspace" : "Free"
        case "legacy-tier": return "Legacy"
        default: return nil
        }
    }

    struct OAuthClient { let id: String; let secret: String }

    /// The Gemini CLI ships its OAuth client in oauth2.js; read it like CodexBar does.
    static func oauthClient() -> OAuthClient? {
        let env = ProcessInfo.processInfo.environment
        if let id = env["GEMINI_OAUTH_CLIENT_ID"], let secret = env["GEMINI_OAUTH_CLIENT_SECRET"] {
            return OAuthClient(id: id, secret: secret)
        }
        let candidates = ["/opt/homebrew/bin/gemini", "/usr/local/bin/gemini",
                          Home.file(".npm-global/bin/gemini").path, Home.file(".bun/bin/gemini").path]
        let sub = "node_modules/@google/gemini-cli/node_modules/@google/gemini-cli-core/dist/src/code_assist/oauth2.js"
        let file = "dist/src/code_assist/oauth2.js"
        for bin in candidates where FileManager.default.fileExists(atPath: bin) {
            let real = (try? FileManager.default.destinationOfSymbolicLink(atPath: bin))
                .map { URL(fileURLWithPath: $0, relativeTo: URL(fileURLWithPath: bin).deletingLastPathComponent()).standardized.path }
                ?? bin
            let base = URL(fileURLWithPath: real).deletingLastPathComponent().deletingLastPathComponent().path
            let paths = ["\(base)/libexec/lib/\(sub)", "\(base)/lib/\(sub)", "\(base)/../gemini-cli-core/\(file)",
                         "\(base)/node_modules/@google/gemini-cli-core/\(file)"]
            for path in paths {
                if let content = try? String(contentsOfFile: path, encoding: .utf8), let c = parse(content) { return c }
            }
        }
        return nil
    }

    static func parse(_ content: String) -> OAuthClient? {
        func match(_ pattern: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: content, range: NSRange(content.startIndex..., in: content)),
                  let r = Range(m.range(at: 1), in: content) else { return nil }
            return String(content[r])
        }
        guard let id = match(#"OAUTH_CLIENT_ID\s*=\s*['"]([\w\-\.]+)['"]"#),
              let secret = match(#"OAUTH_CLIENT_SECRET\s*=\s*['"]([\w\-]+)['"]"#) else { return nil }
        return OAuthClient(id: id, secret: secret)
    }

    static func refresh(_ refreshToken: String, client: OAuthClient) async throws -> (token: String, expiresIn: Double) {
        var req = URLRequest(url: tokenURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var comps = URLComponents()
        comps.queryItems = [
            .init(name: "client_id", value: client.id), .init(name: "client_secret", value: client.secret),
            .init(name: "refresh_token", value: refreshToken), .init(name: "grant_type", value: "refresh_token"),
        ]
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
        let json = try await HTTP.json(req).0 as? [String: Any] ?? [:]
        guard let token = json.string("access_token") else { throw ProviderError(String(localized: "Couldn't refresh the Gemini token")) }
        return (token, json.double("expires_in") ?? 3600)
    }
}
