import Darwin
import Foundation

/// Antigravity quota via its local language server or standalone usage command.
/// Ported from CodexBar: AntigravityStatusProbe.swift, AntigravityQuotaSummaryParser.swift,
/// AntigravityLocalhostSession.swift.
struct AntigravityProvider: UsageProvider {
    let tool = ToolID.antigravity
    static let summaryPath = "/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary"
    static let statusPath = "/exa.language_server_pb.LanguageServerService/GetUserStatus"
    static let metadata: [String: Any] = ["metadata": [
        "ideName": "antigravity", "extensionName": "antigravity", "ideVersion": "unknown", "locale": "en",
    ]]

    struct Server { let csrf: String; let ports: [Int] }

    func fetch() async throws -> ToolUsage {
        do {
            return try await Self.fetchDesktop()
        } catch {
            try Task.checkCancellation()
            guard let binary = Self.usageCLI() else { throw error }
            guard let output = Shell.run(binary, ["usage", "--json"], timeout: 20),
                  let data = output.data(using: .utf8),
                  let report = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  report.string("status") == "SUCCESS",
                  let command = report.dict("command"), command.string("name") == "usage",
                  let payload = command.dict("data"),
                  let windows = Self.summaryWindows(payload), !windows.isEmpty else {
                throw ProviderError(String(localized: "Couldn't read Antigravity quota. Check your Antigravity sign-in."))
            }
            return ToolUsage(windows: windows)
        }
    }

    private static func usageCLI() -> String? {
        let paths = [Home.file(".local/bin/agy").path, "/opt/homebrew/bin/agy", "/usr/local/bin/agy"]
        guard let binary = paths.first(where: FileManager.default.isExecutableFile(atPath:)),
              let version = Shell.run(binary, ["--version"], timeout: 3)?
                .trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".").compactMap({ Int($0) }),
              version.count >= 3,
              !version.lexicographicallyPrecedes([1, 5, 22]) else { return nil }
        return binary
    }

    private static func fetchDesktop() async throws -> ToolUsage {
        let server = try Self.discover()
        var lastError: Error = ProviderError(String(localized: "Couldn't find Antigravity's port"))
        for port in server.ports {
            let status = try? await Self.post(Self.statusPath, body: Self.metadata, port: port, csrf: server.csrf)
            let plan = Self.plan(from: status)
            do {
                let summary = try await Self.post(Self.summaryPath, body: ["forceRefresh": true], port: port, csrf: server.csrf)
                if let windows = Self.summaryWindows(summary), !windows.isEmpty {
                    return ToolUsage(windows: windows, detectedPlan: plan)
                }
                lastError = ProviderError(String(localized: "Antigravity returned no quota data"))
            } catch {
                lastError = error
            }
            if let status, let windows = Self.modelWindows(status), !windows.isEmpty {
                return ToolUsage(windows: windows, detectedPlan: plan)
            }
        }
        throw lastError
    }

    // MARK: Discovery

    static func discover() throws -> Server {
        let serverRegex = try! NSRegularExpression(pattern: #"(^|[/\\])language(?:_|-)server(?:[_-][a-z0-9]+)*(?:\.exe)?(\s|$)"#)
        let ps = Shell.run("/bin/ps", ["-axww", "-o", "pid=,command="]) ?? ""
        var foundServer = false
        var foundCredential = false
        for line in ps.split(separator: "\n") {
            let text = String(line).trimmingCharacters(in: .whitespaces)
            let lower = text.lowercased()
            guard serverRegex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)) != nil,
                  lower.contains("antigravity.app/") || lower.contains("/antigravity/")
                  || (lower.contains("--app_data_dir") && lower.contains("antigravity")) else { continue }
            guard let pidString = text.split(separator: " ").first, let pid = Int32(pidString) else { continue }
            foundServer = true
            guard let csrf = flag("--csrf_token", in: text) ?? desktopCSRFToken(pid: pid) else { continue }
            foundCredential = true
            var ports = listeningPorts(pid: pid)
            if let preferredPort = flag("--https_server_port", in: text).flatMap(Int.init),
               let index = ports.firstIndex(of: preferredPort) {
                ports.remove(at: index)
                ports.insert(preferredPort, at: 0)
            }
            if !ports.isEmpty { return Server(csrf: csrf, ports: ports) }
        }
        if foundCredential {
            throw ProviderError(String(localized: "Couldn't find Antigravity's port"))
        }
        if foundServer {
            throw ProviderError(String(localized: "Couldn't authenticate with Antigravity's local server. Try reopening Antigravity."))
        }
        throw ProviderError(String(localized: "Antigravity isn't running. Its quota is read automatically when the app is open."))
    }

    static func flag(_ name: String, in command: String) -> String? {
        let pattern = NSRegularExpression.escapedPattern(for: name) + #"[=\s]+([^\s]+)"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: command, range: NSRange(command.startIndex..., in: command)),
              let r = Range(m.range(at: 1), in: command) else { return nil }
        return String(command[r])
    }

    static func listeningPorts(pid: Int32) -> [Int] {
        guard let out = Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-p", "\(pid)"]) else { return [] }
        let re = try! NSRegularExpression(pattern: #":(\d+)\s+\(LISTEN\)"#)
        return re.matches(in: out, range: NSRange(out.startIndex..., in: out)).compactMap {
            Range($0.range(at: 1), in: out).flatMap { Int(out[$0]) }
        }
    }

    /// New desktop launchers pass the local quota credential in the environment.
    /// Adapted from CodexBar's AntigravityStatusProbe+DesktopAuth.swift (MIT).
    private static func desktopCSRFToken(pid: Int32) -> String? {
        guard let before = desktopProcess(pid: pid), let token = processEnvironmentToken(pid: pid),
              let after = desktopProcess(pid: pid), after.path == before.path,
              after.info.pbi_start_tvsec == before.info.pbi_start_tvsec,
              after.info.pbi_start_tvusec == before.info.pbi_start_tvusec else { return nil }
        return token
    }

    private static func desktopProcess(pid: Int32) -> (path: String, info: proc_bsdinfo)? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == geteuid() else { return nil }
        var pathBytes = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &pathBytes, UInt32(pathBytes.count)) > 0 else { return nil }
        let path = String(cString: pathBytes)
        guard path.lowercased().contains("/antigravity.app/contents/resources/bin/language_server") else { return nil }
        return (path, info)
    }

    private static func processEnvironmentToken(pid: Int32) -> String? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        let countSize = MemoryLayout<Int32>.size
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, (countSize...1_048_576).contains(size) else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0, size >= countSize else { return nil }
        let argc = Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        let records = bytes[countSize..<size]
        // Darwin returns argc, a NUL-terminated executable path, padding, argv, then envp.
        guard (1...records.count).contains(argc), let pathEnd = records.firstIndex(of: 0),
              let argsStart = records[(pathEnd + 1)...].firstIndex(where: { $0 != 0 }) else { return nil }
        var offset = argsStart
        for _ in 0..<argc {
            guard let end = records[offset...].firstIndex(of: 0) else { return nil }
            offset = end + 1
        }
        let key = Array("ANTIGRAVITY_SERVER_CSRF_TOKEN=".utf8)
        while offset < size, bytes[offset] != 0 {
            guard let end = records[offset...].firstIndex(of: 0) else { return nil }
            let entry = records[offset..<end]
            if entry.starts(with: key), entry.count > key.count {
                return String(bytes: entry.dropFirst(key.count), encoding: .utf8)
            }
            offset = end + 1
        }
        return nil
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
        if let f = bucket.double("remainingFraction") ?? bucket.double("remaining_fraction") { return f }
        if let r = bucket.dict("remaining"), let f = r.double("remainingFraction") { return f }
        if let r = bucket.dict("remaining"), r.string("case") == "remainingFraction" { return r.double("value") }
        return nil
    }

    static func summaryWindows(_ json: [String: Any]) -> [UsageWindow]? {
        let payload = json.dict("response") ?? json.dict("summary") ?? json
        guard let groups = payload.array("groups") else { return nil }
        return groups.flatMap { group -> [UsageWindow] in
            let name = group.string("displayName") ?? group.string("name") ?? String(localized: "Quota")
            let buckets = (group.array("buckets") ?? []).filter { ($0["disabled"] as? Bool) != true }
            let pairs = buckets.compactMap { bucket -> (bucket: [String: Any], remaining: Double)? in
                guard let remaining = fraction(bucket), (0...1).contains(remaining) else { return nil }
                return (bucket, remaining)
            }
            func window(_ label: String, _ bucket: [String: Any], _ fraction: Double,
                        weekly: Bool = false, group: String? = nil) -> UsageWindow {
                UsageWindow(label: label, usedPercent: (1 - fraction) * 100,
                            resetsAt: DateParse.iso(bucket.string("resetTime") ?? bucket.string("reset_time")
                                ?? bucket["resetTime"].map { "\($0)" }),
                            isWeekly: weekly, group: group)
            }
            let known = [("5h", WindowLabel.fiveHour), ("weekly", WindowLabel.weekly)].compactMap { period, label -> UsageWindow? in
                let matches = pairs.filter { pair in
                    let bucket = pair.bucket
                    let id = bucket.string("bucketId") ?? bucket.string("id") ?? ""
                    return bucket.string("window")?.lowercased() == period || id.lowercased().hasSuffix("-\(period)")
                }
                guard let best = matches.min(by: { $0.remaining < $1.remaining }) else { return nil }
                return window(label, best.bucket, best.remaining, weekly: period == "weekly", group: name)
            }
            if !known.isEmpty { return known }
            guard let best = pairs.min(by: { $0.remaining < $1.remaining }) else { return [] }
            return [window(name, best.bucket, best.remaining)]
        }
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

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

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
