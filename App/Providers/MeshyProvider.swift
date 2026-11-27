import Foundation

/// Meshy credit balance via the public API (GET /openapi/v1/balance).
/// Same endpoint the meshy-3d-assets tooling uses.
struct MeshyProvider: UsageProvider {
    let tool = ToolID.meshy
    static let url = URL(string: "https://api.meshy.ai/openapi/v1/balance")!

    func fetch() async throws -> ToolUsage {
        guard let key = SecretStore.get(SecretStore.meshyKey) ?? ProcessInfo.processInfo.environment["MESHY_API_KEY"] else {
            throw ProviderError(String(localized: "No Meshy API key. Add one in Settings."))
        }
        var req = URLRequest(url: Self.url)
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let json: [String: Any]
        do {
            json = try await HTTP.json(req).0 as? [String: Any] ?? [:]
        } catch let e as HTTPStatusError where e.status == 401 || e.status == 403 {
            throw ProviderError(String(localized: "Invalid Meshy API key."))
        }
        guard let balance = json.double("balance") else { throw ProviderError(String(localized: "Couldn't read the Meshy response")) }
        // Total is filled from the user's "monthly credits" setting, if given (AppState).
        return ToolUsage(credits: Credits(remaining: balance, total: nil))
    }
}
