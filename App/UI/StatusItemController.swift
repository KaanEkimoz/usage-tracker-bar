import AppKit
import Observation
import SwiftUI

/// Menu bar item. Left click toggles the usage panel; right click (or ⌃-click) shows
/// a small menu with Settings and Quit — the standard macOS menu bar extra behavior,
/// which SwiftUI's MenuBarExtra can't do.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let state: AppState
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private lazy var contextMenu: NSMenu = {
        let menu = NSMenu()
        let settings = NSMenuItem(title: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let refresh = NSMenuItem(title: String(localized: "Refresh"), action: #selector(refreshAll), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: String(localized: "Quit Usage Tracker"), action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }()

    init(state: AppState) {
        self.state = state
        super.init()

        let hosting = NSHostingController(rootView: MenuPanel(openSettings: { tool in
            SettingsWindowController.shared.show(focus: tool)
        }).environment(state))
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
        }
        render()
    }

    // MARK: Icon

    /// Re-renders whenever the observed usage changes.
    private func render() {
        withObservationTracking {
            let top = state.mostUsed
            guard let button = statusItem.button else { return }
            button.image = MenuBarIcon.image(used: top?.used)
            if let t = top, t.used >= 75 {
                button.title = " " + Fmt.percent(t.used)
                button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            } else {
                button.title = ""
            }
            button.setAccessibilityLabel(top.map {
                String(localized: "Usage Tracker, highest: \($0.tool.displayName) \(Fmt.percent($0.used)) used")
            } ?? "Usage Tracker")
        } onChange: { [weak self] in
            Task { @MainActor in self?.render() }
        }
    }

    // MARK: Actions

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            statusItem.menu = contextMenu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil   // keep left click for the panel
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            // Fresh numbers on open, but don't hammer the APIs on every click.
            if (state.lastRefresh ?? .distantPast) < .now.addingTimeInterval(-60) {
                Task { await state.refreshAll() }
            }
        }
    }

    @objc private func openSettings() { SettingsWindowController.shared.show(focus: nil) }
    @objc private func refreshAll() { Task { await state.refreshAll() } }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// Owns the Settings window so it can be opened from AppKit (status menu) and SwiftUI alike.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show(focus tool: ToolID?) {
        AppState.shared.settingsFocus = tool
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView()
                .environment(AppState.shared)
                .frame(minWidth: 680, minHeight: 500))
            let w = NSWindow(contentViewController: hosting)
            w.title = String(localized: "Usage Tracker Settings")
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 760, height: 560))
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
