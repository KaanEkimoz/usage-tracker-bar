import AppKit

@MainActor
enum Feedback {
    nonisolated static let repository = "KaanEkimoz/usage-tracker-bar"

    enum Kind {
        case problem, feature
    }

    static func open(_ kind: Kind) {
        if let url = issueURL(kind) {
            NSWorkspace.shared.open(url)
        }
    }

    static func issueURL(_ kind: Kind) -> URL? {
        let prompts: [String]
        switch kind {
        case .problem:
            prompts = [
                String(localized: "What happened?"),
                String(localized: "How can we reproduce it?"),
                String(localized: "What did you expect?"),
            ]
        case .feature:
            prompts = [
                String(localized: "What would you like AI Usage Tracker to do?"),
                String(localized: "How would it help?"),
            ]
        }
        var components = URLComponents(string: "https://github.com/\(repository)/issues/new")
        components?.queryItems = [
            URLQueryItem(name: "body", value: prompts.map { "### \($0)" }.joined(separator: "\n\n\n")),
        ]
        return components?.url
    }

    static var diagnostics: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let language = Bundle.main.preferredLocalizations.first ?? "?"
        return """
        AI Usage Tracker \(version) (\(build))
        macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)
        Language: \(language)
        """
    }

    static func copyDiagnostics() -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(diagnostics, forType: .string)
    }
}
