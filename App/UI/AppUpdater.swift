import AppKit
import Sparkle

@MainActor
final class AppUpdater: NSObject, SPUUpdaterDelegate {
    static let shared = AppUpdater()

    private var source: GitHubUpdateSource?
    private var isPreparing = false
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)

    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        guard !isPreparing else { return }
        if controller.updater.sessionInProgress {
            controller.checkForUpdates(nil)
            return
        }
        isPreparing = true
        Task {
            defer { isPreparing = false }
            do {
                let source = try await GitHubUpdateSource.load()
                guard controller.updater.canCheckForUpdates else { return }
                self.source = source
                controller.updater.httpHeaders = source.headers
                controller.checkForUpdates(nil)
            } catch {
                let alert = NSAlert()
                alert.messageText = String(localized: "Couldn’t Check for Updates")
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: String(localized: "Open Releases"))
                alert.addButton(withTitle: String(localized: "Cancel"))
                if alert.runModal() == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(GitHubUpdateSource.releasesURL)
                }
            }
        }
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        source?.feedURL.absoluteString
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        guard let source, item.fileURL == source.browserArchiveURL else {
            throw ProviderError(String(localized: "The signed update doesn’t match the GitHub release."))
        }
    }

    func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate item: SUAppcastItem) -> Bool {
        false // Release notes are embedded in our signed feed.
    }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        // Sparkle applies the feed headers to the download by default. Credentials are only
        // needed for the verified GitHub API asset, never for the browser download URL.
        request.setValue(nil, forHTTPHeaderField: "Authorization")
        request.setValue(nil, forHTTPHeaderField: "Accept")
        guard let source, request.url == source.browserArchiveURL else { return }
        request.url = source.archiveURL
        for (header, value) in source.headers {
            request.setValue(value, forHTTPHeaderField: header)
        }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        updater.httpHeaders = nil
        source = nil
    }
}

struct GitHubUpdateSource {
    static let releasesURL = URL(string: "https://github.com/\(Feedback.repository)/releases")!
    private static let apiURL = URL(string: "https://api.github.com/repos/\(Feedback.repository)/releases")!

    let feedURL: URL
    let archiveURL: URL
    let browserArchiveURL: URL
    let headers: [String: String]

    private struct Release: Decodable {
        let tagName: String
        let assets: [Asset]
    }

    private struct Asset: Decodable {
        let id: Int
        let name: String
        let browserDownloadUrl: URL

        var apiURL: URL { GitHubUpdateSource.apiURL.appendingPathComponent("assets/\(id)") }
    }

    static func load() async throws -> GitHubUpdateSource {
        // The CLI grants access to the private repo using the user's existing sign-in.
        guard let token = await Task.detached(priority: .utility, operation: { CopilotProvider.ghToken() }).value else {
            throw ProviderError(String(localized: "Sign in with GitHub CLI using gh auth login and try again."))
        }
        var request = URLRequest(url: apiURL.appendingPathComponent("latest"), timeoutInterval: 15)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await HTTP.session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ProviderError(String(localized: "Couldn’t read the private GitHub release. Check that your account has access."))
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let latest = try decoder.decode(Release.self, from: data)
        let version = latest.tagName.hasPrefix("v") ? String(latest.tagName.dropFirst()) : latest.tagName
        let archiveName = "UsageTracker-\(version).dmg"
        guard let feed = latest.assets.first(where: { $0.name == "appcast.xml" && $0.id > 0 }),
              let archive = latest.assets.first(where: { $0.name == archiveName && $0.id > 0 }) else {
            throw ProviderError(String(localized: "The latest GitHub release doesn’t include a Sparkle update."))
        }
        return GitHubUpdateSource(
            feedURL: feed.apiURL,
            archiveURL: archive.apiURL,
            browserArchiveURL: archive.browserDownloadUrl,
            headers: ["Authorization": "Bearer \(token)", "Accept": "application/octet-stream"])
    }
}
