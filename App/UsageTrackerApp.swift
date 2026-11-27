import AppKit
import SwiftUI

@main
struct UsageTrackerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            MenuPanel()
                .environment(state)
        } label: {
            Image(systemName: "gauge.with.dots.needle.50percent")
                .accessibilityLabel("Usage Tracker")
        }
        .menuBarExtraStyle(.window)

        Window("Usage Tracker Ayarları", id: "settings") {
            SettingsView()
                .environment(state)
                .frame(minWidth: 680, minHeight: 500)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            #if DEBUG
            if await SnapshotRenderer.runIfRequested() { NSApp.terminate(nil); return }
            #endif
            AppState.shared.start()
        }
    }
}
