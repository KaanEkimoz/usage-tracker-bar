import AppKit
import Observation
import SwiftUI

/// Left click toggles the usage panel. Right click (or ⌃-click) opens its shortcut menu.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let state: AppState
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()

    private func makeContextMenu() -> NSMenu {
        state.refreshLoginItemStatus()
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(toolMenuItem(
            title: String(localized: "Tool Settings"), tools: state.toolOrder, action: #selector(openToolSettings(_:))))
        let accountTools = state.enabledTools.filter { $0.subscriptionURL != nil }
        if !accountTools.isEmpty {
            menu.addItem(toolMenuItem(
                title: String(localized: "Account Pages"), tools: accountTools, action: #selector(openAccountPage(_:))))
        }
        menu.addItem(.separator())
        let login = menu.addItem(
            withTitle: String(localized: "Open at login"), action: #selector(toggleOpenAtLogin), keyEquivalent: "")
        login.target = self
        login.state = state.opensAtLogin ? .on : state.loginItemStatus == .requiresApproval ? .mixed : .off
        menu.addItem(
            withTitle: String(localized: "Check for Updates…"), action: #selector(checkForUpdates), keyEquivalent: "")
            .target = self
        menu.addItem(
            withTitle: String(localized: "Report a Problem…"), action: #selector(reportProblem), keyEquivalent: "")
            .target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit AI Usage Tracker"), action: #selector(quit), keyEquivalent: "q").target = self
        return menu
    }

    private func toolMenuItem(title: String, tools: [ToolID], action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        for tool in tools {
            let item = submenu.addItem(withTitle: tool.displayName, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = tool.rawValue
        }
        parent.submenu = submenu
        return parent
    }

    init(state: AppState) {
        self.state = state
        super.init()

        let hosting = NSHostingController(rootView: MenuPanel(openSettings: { tool in
            SettingsWindowController.shared.show(focus: tool)
        }).environment(state))
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        popover.behavior = .transient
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
            let weekly = state.showWeeklySummary
            let top: (tool: ToolID, used: Double)?
            if weekly {
                top = state.primaryWeeklyUsage.flatMap { primary in
                    primary.used.map { (primary.tool, $0) }
                }
            } else {
                top = state.mostUsed
            }
            guard let button = statusItem.button else { return }
            button.image = MenuBarIcon.image(used: top?.used)
            if let t = top, weekly || t.used >= 75 {
                button.title = " " + Fmt.percent(t.used)
                button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            } else {
                button.title = ""
            }
            let label = top.map { item in
                let name = item.tool.displayName
                let percent = Fmt.percent(item.used)
                return weekly
                    ? String(localized: "AI Usage Tracker, \(name) weekly: \(percent) used")
                    : String(localized: "AI Usage Tracker, highest: \(name) \(percent) used")
            } ?? "AI Usage Tracker"
            button.setAccessibilityLabel(label)
            button.toolTip = label
        } onChange: { [weak self] in
            Task { @MainActor in self?.render() }
        }
    }

    // MARK: Actions

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            statusItem.menu = makeContextMenu()
            statusItem.button?.performClick(nil)
            statusItem.menu = nil   // keep left click for the panel
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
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

    @objc private func openToolSettings(_ item: NSMenuItem) {
        guard let rawValue = item.representedObject as? String, let tool = ToolID(rawValue: rawValue) else { return }
        SettingsWindowController.shared.show(focus: tool)
    }

    @objc private func openAccountPage(_ item: NSMenuItem) {
        guard let rawValue = item.representedObject as? String, let url = ToolID(rawValue: rawValue)?.subscriptionURL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func toggleOpenAtLogin() {
        state.refreshLoginItemStatus()
        state.setOpensAtLogin(!state.opensAtLogin)
    }

    @objc private func checkForUpdates() {
        AppUpdater.shared.checkForUpdates()
    }

    @objc private func reportProblem() {
        Feedback.open(.problem)
    }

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
            w.title = String(localized: "AI Usage Tracker Settings")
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
