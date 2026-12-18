import Foundation
import Security

struct ProviderError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

protocol UsageProvider: Sendable {
    var tool: ToolID { get }
    func fetch() async throws -> ToolUsage
}

enum HTTP {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.httpCookieStorage = nil
        return URLSession(configuration: config)
    }()

    static func json(_ request: URLRequest, session: URLSession = HTTP.session) async throws -> (Any, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderError(String(localized: "Invalid response")) }
        let object = (try? JSONSerialization.jsonObject(with: data)) ?? [:]
        if !(200..<300).contains(http.statusCode) {
            let body = String(data: data.prefix(300), encoding: .utf8) ?? ""
            throw HTTPStatusError(status: http.statusCode, body: body, json: object)
        }
        return (object, http)
    }
}

struct HTTPStatusError: LocalizedError {
    let status: Int
    let body: String
    let json: Any
    var errorDescription: String? {
        switch status {
        case 401: String(localized: "Session expired (401)")
        case 403: String(localized: "Access denied (403)")
        case 429: String(localized: "Rate limited (429); will retry shortly")
        default: "HTTP \(status)"
        }
    }
}

/// Small JSON helpers for loosely-typed responses.
extension Dictionary where Key == String, Value == Any {
    func dict(_ key: String) -> [String: Any]? { self[key] as? [String: Any] }
    func array(_ key: String) -> [[String: Any]]? { self[key] as? [[String: Any]] }
    func string(_ key: String) -> String? {
        if let s = self[key] as? String, !s.isEmpty { return s }
        return nil
    }
    func double(_ key: String) -> Double? {
        switch self[key] {
        case let n as NSNumber: n.doubleValue
        case let s as String: Double(s)
        default: nil
        }
    }
}

enum DateParse {
    static func iso(_ string: String?) -> Date? {
        guard let string else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFraction.date(from: string) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: string) { return d }
        if let seconds = Double(string) { return Date(timeIntervalSince1970: seconds) }
        return nil
    }

    static func unixSeconds(_ value: Double?) -> Date? {
        guard let value, value > 0 else { return nil }
        // Tolerate milliseconds.
        return Date(timeIntervalSince1970: value > 10_000_000_000 ? value / 1000 : value)
    }
}

enum JWT {
    static func payload(_ token: String) -> [String: Any]? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

enum Shell {
    static var githubCLIPath: String? {
        ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", Home.file(".local/bin/gh").path]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs a binary and returns stdout. Used for `security`, `ps`, `lsof`.
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 8) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let out = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // Drain stdout concurrently: large output (e.g. `ps`) would otherwise fill the pipe and block.
        let box = DataBox()
        let reader = Thread { box.data = out.fileHandleForReading.readDataToEndOfFile() }
        reader.start()
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline { usleep(20_000) }
        if process.isRunning { process.terminate(); return nil }
        while !reader.isFinished, Date() < deadline.addingTimeInterval(2) { usleep(10_000) }
        let data = box.data
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// The app's own secrets (API keys / pasted tokens) live in the login Keychain.
enum SecretStore {
    private static let service = "com.kaanekimoz.usagetracker"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }

    static func set(_ value: String?, for account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static let elevenLabsKey = "elevenlabs.apiKey"
    static let grokToken = "grok.token"
    static let meshyKey = "meshy.apiKey"
    static let copilotToken = "copilot.githubToken"
}

enum Home {
    static var url: URL { FileManager.default.homeDirectoryForCurrentUser }
    static func file(_ path: String) -> URL { url.appendingPathComponent(path) }

    static func readJSON(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}
