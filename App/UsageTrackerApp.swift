import AppKit
import SwiftUI

@main
struct UsageTrackerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The menu bar item and the Settings window are AppKit-managed (StatusItemController);
        // SwiftUI needs at least one scene.
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            #if DEBUG
            if await SnapshotRenderer.runIfRequested() { NSApp.terminate(nil); return }
            #endif
            statusItem = StatusItemController(state: AppState.shared)
            AppState.shared.start()
        }
    }
}
