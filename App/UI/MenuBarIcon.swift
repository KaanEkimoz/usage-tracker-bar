import AppKit
import SwiftUI

/// Menu bar icon: a ring filled to the most-used limit across all tracked tools.
/// A percentage appears next to it only when it matters (75%+ used).
struct MenuBarLabel: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let top = state.mostUsed
        HStack(spacing: 3) {
            Image(nsImage: MenuBarIcon.image(used: top?.used))
            if let t = top, t.used >= 75 {
                Text(Fmt.percent(t.used))
                    .monospacedDigit()
            }
        }
        .accessibilityLabel(top.map { "Usage Tracker, en yüksek: \($0.tool.displayName) %\(Int($0.used.rounded())) kullanıldı" }
                            ?? "Usage Tracker")
    }
}

enum MenuBarIcon {
    /// Template image so macOS tints it for light/dark menu bars and the highlighted state.
    static func image(used: Double?) -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: false) { rect in
            let line: CGFloat = 2
            let inset = rect.insetBy(dx: line / 2 + 0.5, dy: line / 2 + 0.5)
            let center = NSPoint(x: inset.midX, y: inset.midY)
            let radius = inset.width / 2

            // Track
            NSColor.black.withAlphaComponent(0.3).setStroke()
            let track = NSBezierPath(ovalIn: inset)
            track.lineWidth = line
            track.stroke()

            // Used arc, clockwise from 12 o'clock.
            let fraction = max(0, min(1, (used ?? 0) / 100))
            if fraction > 0 {
                NSColor.black.setStroke()
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                              endAngle: 90 - 360 * fraction, clockwise: true)
                arc.lineWidth = line
                arc.lineCapStyle = .round
                arc.stroke()
            }

            // Center dot when there's no data yet, so the icon never looks broken.
            if used == nil {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: center.x - 1.5, y: center.y - 1.5, width: 3, height: 3)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
