import Foundation

/// Antigravity quota via its local language server (Connect JSON over https://127.0.0.1).
/// Ported from CodexBar: AntigravityStatusProbe.swift, AntigravityQuotaSummaryParser.swift,
/// AntigravityLocalhostSession.swift. Works while Antigravity is running.
struct AntigravityProvider: UsageProvider {
    let tool = ToolID.antigravity
    static let summaryPath = "/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary"
    static let statusPath = "/exa.language_server_pb.LanguageServerService/GetUserStatus"
    static let metadata: [String: Any] = ["metadata": [
        "ideName": "antigravity", "extensionName": "antigravity", "ideVersion": "unknown", "locale": "en",
    ]]

    struct Server { let pid: Int; let csrf: String; let ports: [Int] }

    func fetch() async throws -> ToolUsage {
        guard let server = Self.discover() else {
            throw ProviderError(String(localized: "Antigravity isn't running. Its quota is read automatically when the app is open."))
        }

        var lastError: Error = ProviderError(String(localized: "Couldn't find Antigravity's port"))
        for port in server.ports {
            do {
                let status = try? await Self.post(Self.statusPath, body: Self.metadata, port: port, csrf: server.csrf)
                let plan = Self.plan(from: status)
                if let summary = try? await Self.post(Self.summaryPath, body: ["forceRefresh": true], port: port, csrf: server.csrf),
                   let windows = Self.summaryWindows(summary), !windows.isEmpty {
                    return ToolUsage(windows: windows, detectedPlan: plan)
                }
                if let status, let windows = Self.modelWindows(status), !windows.isEmpty {
                    return ToolUsage(windows: windows, detectedPlan: plan)
                }
                lastError = ProviderError(String(localized: "Antigravity returned no quota data"))
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: Discovery

    static func discover() -> Server? {
        guard let ps = Shell.run("/bin/ps", ["-ax", "-o", "pid=,command="]) else { return nil }
        let serverRegex = try! NSRegularExpression(pattern: #"(^|[/\\])language(?:_|-)server(?:[_-][a-z0-9]+)*(?:\.exe)?(\s|$)"#)
        for line in ps.split(separator: "\n") {
            let text = String(line).trimmingCharacters(in: .whitespaces)
            let lower = text.lowercased()
            guard serverRegex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)) != nil,
                  lower.contains("antigravity.app/") || lower.contains("/antigravity/")
                  || (lower.contains("--app_data_dir") && lower.contains("antigravity")) else { continue }
            guard let pidString = text.split(separator: " ").first, let pid = Int(pidString),
                  let csrf = flag("--csrf_token", in: text) else { continue }
            var ports: [Int] = []
            if let p = flag("--https_server_port", in: text).flatMap(Int.init) { ports.append(p) }
            for p in listeningPorts(pid: pid) where !ports.contains(p) { ports.append(p) }
            if !ports.isEmpty { return Server(pid: pid, csrf: csrf, ports: ports) }
        }
        return nil
    }

    static func flag(_ name: String, in command: String) -> String? {
        let pattern = NSRegularExpression.escapedPattern(for: name) + #"[=\s]+([^\s]+)"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: command, range: NSRange(command.startIndex..., in: command)),
              let r = Range(m.range(at: 1), in: command) else { return nil }
        return String(command[r])
    }

    static func listeningPorts(pid: Int) -> [Int] {
        guard let out = Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-p", "\(pid)"]) else { return [] }
        let re = try! NSRegularExpression(pattern: #":(\d+)\s+\(LISTEN\)"#)
        return re.matches(in: out, range: NSRange(out.startIndex..., in: out)).compactMap {
            Range($0.range(at: 1), in: out).flatMap { Int(out[$0]) }
        }
    }

    // MARK: Requests

    static func post(_ path: String, body: [String: Any], port: Int, csrf: String) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://127.0.0.1:\(port)\(path)")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        req.setValue(csrf, forHTTPHeaderField: "X-Codeium-Csrf-Token")
        let (object, _) = try await HTTP.json(req, session: LocalhostTrust.session)
        guard let json = object as? [String: Any] else { throw ProviderError(String(localized: "Couldn't read the Antigravity response")) }
        if let code = json["code"], !(["0", "ok", "success"].contains("\(code)".lowercased())) {
            throw ProviderError("Antigravity hata: \(code)")
        }
        return json
    }

    // MARK: Parsing

    static func fraction(_ bucket: [String: Any]) -> Double? {
        if let f = bucket.double("remainingFraction") { return f }
        if let r = bucket.dict("remaining"), let f = r.double("remainingFraction") { return f }
        if let r = bucket.dict("remaining"), r.string("case") == "remainingFraction" { return r.double("value") }
        return nil
    }

    static func summaryWindows(_ json: [String: Any]) -> [UsageWindow]? {
        let payload = json.dict("response") ?? json.dict("summary") ?? json
        guard let groups = payload.array("groups") else { return nil }
        var windows: [UsageWindow] = []
        for group in groups {
            let name = group.string("displayName") ?? group.string("name") ?? String(localized: "Quota")
            let buckets = (group.array("buckets") ?? []).filter { ($0["disabled"] as? Bool) != true }
            // The tightest bucket of each group represents it.
            let pairs = buckets.compactMap { b in fraction(b).map { (b, $0) } }
            guard let (bucket, f) = pairs.min(by: { $0.1 < $1.1 }) else { continue }
            windows.append(UsageWindow(label: name, usedPercent: (1 - f) * 100,
                                       resetsAt: DateParse.iso(bucket.string("resetTime") ?? (bucket["resetTime"].map { "\($0)" }))))
        }
        return windows
    }

    static func modelWindows(_ json: [String: Any]) -> [UsageWindow]? {
        guard let configs = json.dict("userStatus")?.dict("cascadeModelConfigData")?.array("clientModelConfigs") else { return nil }
        let windows = configs.compactMap { c -> UsageWindow? in
            guard let q = c.dict("quotaInfo"), let f = q.double("remainingFraction") else { return nil }
            return UsageWindow(label: c.string("label") ?? "Model", usedPercent: (1 - f) * 100,
                               resetsAt: DateParse.iso(q.string("resetTime")))
        }
        return Array(windows.sorted { $0.usedPercent > $1.usedPercent }.prefix(3))
    }

    static func plan(from status: [String: Any]?) -> String? {
        guard let user = status?.dict("userStatus") else { return nil }
        // planInfo says "Pro" even for Ultra, so prefer userTier (CodexBar note).
        if let tier = user.dict("userTier")?.string("name") { return tier }
        let info = user.dict("planStatus")?.dict("planInfo")
        return info?.string("planDisplayName") ?? info?.string("displayName") ?? info?.string("planName")
    }
}

/// Accepts the language server's self-signed certificate, for 127.0.0.1 only.
final class LocalhostTrust: NSObject, URLSessionDelegate, @unchecked Sendable {
    static let session = URLSession(configuration: .ephemeral, delegate: LocalhostTrust(), delegateQueue: nil)

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           challenge.protectionSpace.host == "127.0.0.1", let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
