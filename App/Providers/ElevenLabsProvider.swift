import Foundation

/// ElevenLabs character credits via the public API.
/// Ported from CodexBar: Resources/Plugins/elevenlabs.ts.
struct ElevenLabsProvider: UsageProvider {
    let tool = ToolID.elevenlabs
    static let url = URL(string: "https://api.elevenlabs.io/v1/user/subscription")!

    func fetch() async throws -> ToolUsage {
        let env = ProcessInfo.processInfo.environment
        guard let key = SecretStore.get(SecretStore.elevenLabsKey) ?? env["ELEVENLABS_API_KEY"] ?? env["XI_API_KEY"] else {
            throw ProviderError(String(localized: "No ElevenLabs API key. Add one in Settings (user_read permission is enough)."))
        }
        var req = URLRequest(url: Self.url)
        req.setValue(key, forHTTPHeaderField: "xi-api-key")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let json: [String: Any]
        do {
            json = try await HTTP.json(req).0 as? [String: Any] ?? [:]
        } catch let e as HTTPStatusError where e.status == 401 || e.status == 403 {
            let detail = (e.json as? [String: Any])?.dict("detail")
            let code = (detail?.string("code") ?? detail?.string("status") ?? "").lowercased()
            if code.contains("permission") { throw ProviderError(String(localized: "The API key lacks the user_read permission.")) }
            throw ProviderError(String(localized: "Invalid ElevenLabs API key."))
        }

        guard let used = json.double("character_count"), let limit = json.double("character_limit") else {
            throw ProviderError(String(localized: "Couldn't read the ElevenLabs response"))
        }
        let percent = limit > 0 ? used / limit * 100 : 0
        let reset = DateParse.unixSeconds(json.double("next_character_count_reset_unix"))
        var plan = json.string("tier").map { $0.replacingOccurrences(of: "_", with: " ").capitalized }
        if let status = json.string("status"), status != "active", let p = plan { plan = "\(p) (\(status))" }
        return ToolUsage(
            windows: [UsageWindow(label: String(localized: "Characters"), usedPercent: percent, resetsAt: reset)],
            credits: Credits(remaining: max(0, limit - used), total: limit, unit: String(localized: "characters")),
            detectedPlan: plan)
    }
}
