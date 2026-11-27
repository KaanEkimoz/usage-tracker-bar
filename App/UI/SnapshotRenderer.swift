#if DEBUG
import AppKit
import SwiftUI
import WidgetKit

/// Debug-only: `UsageTracker --render-snapshots <dir>` renders the panel and settings
/// in light and dark mode to PNGs, then exits. Used to check the UI without clicking.
enum SnapshotRenderer {
    @MainActor
    static func runIfRequested() async -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--render-snapshots"), i + 1 < args.count else { return false }
        let dir = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let state = AppState.shared
        await state.refreshAll()
        // Exercise reordering: move Meshy to the top, render, then restore the user's order.
        let savedOrder = state.toolOrder
        if args.contains("--test-reorder"), let from = state.toolOrder.firstIndex(of: .meshy) {
            state.moveTools(from: IndexSet(integer: from), to: 0)
        }
        defer { if args.contains("--test-reorder") { state.toolOrder = savedOrder } }

        for scheme in [ColorScheme.light, .dark] {
            let name = scheme == .light ? "light" : "dark"
            // Menu bar icon at several fill levels, enlarged for review.
            render(HStack(spacing: 18) {
                ForEach([nil, 0, 12, 60, 90] as [Double?], id: \.self) { r in
                    Image(nsImage: MenuBarIcon.image(used: r)).resizable().frame(width: 48, height: 48)
                }
            }.padding(20), scheme: scheme, to: dir.appendingPathComponent("menubar-\(name).png"))
            render(MenuPanel().environment(state), scheme: scheme, to: dir.appendingPathComponent("panel-\(name).png"))
            // macOS widget sizes (points): live data and the full design preview.
            for (snap, tag) in [(SharedStore.read() ?? .preview, "live"), (DashboardSnapshot.preview, "demo")] {
                for (fam, size, label) in [(WidgetFamily.systemSmall, CGSize(width: 170, height: 170), "small"),
                                           (.systemMedium, CGSize(width: 364, height: 170), "medium"),
                                           (.systemLarge, CGSize(width: 364, height: 382), "large")] {
                    render(DashboardWidgetView(snap: snap, family: fam)
                            .padding(16)
                            .frame(width: size.width, height: size.height, alignment: .topLeading)
                            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .padding(20),
                           scheme: scheme, to: dir.appendingPathComponent("widget-\(tag)-\(label)-\(name).png"))
                }
            }
            render(ToolSettings(tool: .higgsfield).environment(state).frame(width: 520, height: 560),
                   scheme: scheme, to: dir.appendingPathComponent("settings-higgsfield-\(name).png"))
            render(ToolSettings(tool: .claude).environment(state).frame(width: 520, height: 640),
                   scheme: scheme, to: dir.appendingPathComponent("settings-\(name).png"))
        }
        return true
    }

    @MainActor
    private static func render(_ view: some View, scheme: ColorScheme, to url: URL) {
        let content = view
            .environment(\.colorScheme, scheme)
            .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.96))
        let hosting = NSHostingView(rootView: content)
        hosting.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = hosting.appearance
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
