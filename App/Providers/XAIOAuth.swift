import AppKit
import CryptoKit
import Foundation
import Network

/// "Sign in with xAI" for Grok usage — no Grok CLI needed.
///
/// Standard OAuth 2.0 authorization-code flow with PKCE for native apps (RFC 8252):
/// the browser opens auth.x.ai, the user signs in, xAI redirects to a one-shot loopback
/// listener on 127.0.0.1, and the code is exchanged for tokens. Tokens live in the Keychain
/// and are refreshed automatically.
///
/// Uses the Grok CLI's public PKCE client (public by design for installed apps), the same
/// endpoints and scope as the Grok CLI / OmniRoute's Grok Build login. Implemented here
/// from scratch; nothing is copied from those projects.
@MainActor
enum XAIOAuth {
    static let clientID = "b1a00492-073a-47ea-816f-4c329264a828"
    static let authorizeURL = URL(string: "https://auth.x.ai/oauth2/authorize")!
    static let tokenURL = URL(string: "https://auth.x.ai/oauth2/token")!
    static let scope = "openid profile email offline_access grok-cli:access"
    static let port: UInt16 = 56122
    static var redirectURI: String { "http://127.0.0.1:\(port)/callback" }

    struct Tokens: Codable {
        var accessToken: String
        var refreshToken: String?
        var expiresAt: Date?
        var email: String?
    }

    enum LoginError: LocalizedError {
        case portBusy, cancelled, stateMismatch, denied(String), exchange(String)
        var errorDescription: String? {
            switch self {
            case .portBusy: String(localized: "Couldn't start the sign-in listener (port in use). Try again.")
            case .cancelled: String(localized: "Sign-in was cancelled.")
            case .stateMismatch: String(localized: "Sign-in response didn't match. Try again.")
            case .denied(let m): String(localized: "xAI denied sign-in: \(m)")
            case .exchange(let m): String(localized: "Couldn't complete sign-in: \(m)")
            }
        }
    }

    // MARK: Stored tokens

    private static let keychainAccount = "grok.oauth"

    static var tokens: Tokens? {
        get {
            guard let raw = SecretStore.get(keychainAccount), let data = raw.data(using: .utf8) else { return nil }
            return try? SharedStore.decoder.decode(Tokens.self, from: data)
        }
        set {
            guard let newValue, let data = try? SharedStore.encoder.encode(newValue) else {
                SecretStore.set(nil, for: keychainAccount); return
            }
            SecretStore.set(String(decoding: data, as: UTF8.self), for: keychainAccount)
        }
    }

    static var isSignedIn: Bool { tokens != nil }

    static func signOut() { tokens = nil }

    /// A valid access token, refreshing it when it expires within 5 minutes.
    static func validAccessToken() async throws -> String? {
        guard var t = tokens else { return nil }
        if let exp = t.expiresAt, exp.addingTimeInterval(-300) < .now, let refresh = t.refreshToken {
            let fresh = try await requestTokens([
                "grant_type": "refresh_token",
                "client_id": clientID,
                "refresh_token": refresh,
            ])
            t.accessToken = fresh.accessToken
            t.refreshToken = fresh.refreshToken ?? refresh
            t.expiresAt = fresh.expiresAt
            t.email = fresh.email ?? t.email
            tokens = t
        }
        return t.accessToken
    }

    // MARK: Sign-in

    private static var activeListener: NWListener?

    static func signIn() async throws -> Tokens {
        activeListener?.cancel()
        let verifier = randomURLSafe(bytes: 96)
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = randomURLSafe(bytes: 24)

        var comps = URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "scope", value: scope),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state),
            .init(name: "nonce", value: randomURLSafe(bytes: 16)),
            .init(name: "plan", value: "generic"),
        ]

        let code = try await waitForCallback(expectedState: state) {
            NSWorkspace.shared.open(comps.url!)
        }
        let t = try await requestTokens([
            "grant_type": "authorization_code",
            "client_id": clientID,
            "code": code,
            "redirect_uri": redirectURI,
            "code_verifier": verifier,
        ])
        tokens = t
        return t
    }

    /// One-shot loopback HTTP listener. Returns the authorization code.
    private static func waitForCallback(expectedState: String, openBrowser: () -> Void) async throws -> String {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        params.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: params) else { throw LoginError.portBusy }
        activeListener = listener

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            let box = ResumeOnce(cont)
            // Give up after 5 minutes so a forgotten browser tab doesn't hold the port.
            DispatchQueue.main.asyncAfter(deadline: .now() + 300) {
                listener.cancel(); box.resume(.failure(LoginError.cancelled))
            }
            listener.stateUpdateHandler = { state in
                if case .failed = state { box.resume(.failure(LoginError.portBusy)) }
            }
            listener.newConnectionHandler = { conn in
                conn.start(queue: .main)
                conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                    let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    // "GET /callback?code=…&state=… HTTP/1.1"
                    let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                    let items = URLComponents(string: "http://127.0.0.1\(target)")?.queryItems ?? []
                    func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

                    guard target.hasPrefix("/callback") else {
                        respond(conn, status: "404 Not Found", body: ""); return
                    }
                    let result: Result<String, Error>
                    if let error = value("error") {
                        result = .failure(LoginError.denied(value("error_description") ?? error))
                    } else if value("state") != expectedState {
                        result = .failure(LoginError.stateMismatch)
                    } else if let code = value("code") {
                        result = .success(code)
                    } else {
                        result = .failure(LoginError.cancelled)
                    }
                    let ok = (try? result.get()) != nil
                    respond(conn, status: "200 OK", body: page(success: ok))
                    listener.cancel()
                    box.resume(result)
                }
            }
            listener.start(queue: .main)
            openBrowser()
        }
    }

    private static func respond(_ conn: NWConnection, status: String, body: String) {
        let bytes = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in conn.cancel() })
    }

    private static func page(success: Bool) -> String {
        let title = success ? String(localized: "Signed in to Grok") : String(localized: "Sign-in failed")
        let text = success ? String(localized: "You can close this tab and return to AI Usage Tracker.")
                           : String(localized: "Return to AI Usage Tracker and try again.")
        return """
        <!doctype html><meta charset="utf-8"><title>AI Usage Tracker</title>
        <style>body{font:15px -apple-system,system-ui;display:grid;place-items:center;height:90vh;margin:0;color:#1d1d1f}
        @media(prefers-color-scheme:dark){body{background:#1e1e1e;color:#f5f5f7}}h1{font-size:20px;margin:0 0 6px}p{opacity:.7;margin:0}</style>
        <div style="text-align:center"><h1>\(title)</h1><p>\(text)</p></div>
        """
    }

    // MARK: Token endpoint

    private static func requestTokens(_ form: [String: String]) async throws -> Tokens {
        var req = URLRequest(url: tokenURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        var comps = URLComponents()
        comps.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let json: [String: Any]
        do {
            json = try await HTTP.json(req).0 as? [String: Any] ?? [:]
        } catch let e as HTTPStatusError {
            let detail = (e.json as? [String: Any])?.string("error_description") ?? (e.json as? [String: Any])?.string("error")
            throw LoginError.exchange(detail ?? e.localizedDescription)
        }
        guard let access = json.string("access_token") else { throw LoginError.exchange("no access_token") }
        let email = json.string("id_token").flatMap { JWT.payload($0) }.flatMap {
            ($0["email"] as? String) ?? ($0["preferred_username"] as? String)
        }
        return Tokens(accessToken: access,
                      refreshToken: json.string("refresh_token"),
                      expiresAt: json.double("expires_in").map { Date.now.addingTimeInterval($0) },
                      email: email)
    }

    // MARK: Helpers

    private static func randomURLSafe(bytes: Int) -> String {
        var data = Data(count: bytes)
        _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, bytes, $0.baseAddress!) }
        return base64URL(data)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Resumes a continuation at most once (timeout vs. callback race).
private final class ResumeOnce: @unchecked Sendable {
    private var cont: CheckedContinuation<String, Error>?
    private let lock = NSLock()
    init(_ cont: CheckedContinuation<String, Error>) { self.cont = cont }
    func resume(_ result: Result<String, Error>) {
        lock.lock(); let c = cont; cont = nil; lock.unlock()
        c?.resume(with: result)
    }
}
