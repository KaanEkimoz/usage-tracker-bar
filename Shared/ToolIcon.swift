import SwiftUI

/// App-icon style tile for a tool: brand-colored rounded square with the brand mark,
/// the way System Settings shows its panes. Recognizable even at small sizes.
/// Marks: CodexBar's ProviderIcon SVGs; ElevenLabs drawn here; Higgsfield from higgsfield.ai/icon.png;
/// Copilot: Primer Octicons copilot-24 (MIT); Meshy from its official GitHub avatar (github.com/meshy-dev); Google Flow from its favicon (gstatic).
struct ToolTile: View {
    let tool: ToolID
    var size: CGFloat = 24

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.235, style: .continuous)
        ZStack {
            shape.fill(tool.tileBackground)
            if tool.isFullColorIcon {
                Image("ProviderIcon-\(tool.rawValue)")
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: tool == .flow ? .fill : .fit)
                    .padding(size * tool.fullColorInset)
                    .clipShape(shape)
            } else if tool.hasBrandMark {
                Image("ProviderIcon-\(tool.rawValue)")
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(tool.glyphStyle)
                    .padding(size * tool.glyphInset)
            } else {
                Image(systemName: tool.symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        // Hairline so black tiles hold their edge in dark mode and white tiles in light mode.
        .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

/// Bare brand mark, for places where a tile would be too heavy.
struct ToolIcon: View {
    let tool: ToolID
    var size: CGFloat = 16

    var body: some View {
        Image("ProviderIcon-\(tool.rawValue)")
            .renderingMode(tool.isFullColorIcon ? .original : .template)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: tool.isFullColorIcon ? size * 0.235 : 0, style: .continuous))
            .foregroundStyle(tool.markStyle)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension ToolID {
    /// Whether a brand mark ships in Brand.xcassets for this tool.
    var hasBrandMark: Bool { true }
    /// Icons that are already a finished app icon (own background and colors).
    var isFullColorIcon: Bool { self == .flow || self == .meshy }
    /// Padding for full-color icons that aren't full-bleed app icons.
    var fullColorInset: CGFloat { self == .meshy ? -0.04 : 0 }

    private static let claudeOrange = Color(red: 0.851, green: 0.467, blue: 0.341) // #D97757
    private static let higgsLime = Color(red: 0.849, green: 0.980, blue: 0.103)
    private static let geminiGradient = LinearGradient(
        colors: [Color(red: 0.259, green: 0.522, blue: 0.957),   // #4285F4
                 Color(red: 0.608, green: 0.447, blue: 0.796),   // #9B72CB
                 Color(red: 0.851, green: 0.396, blue: 0.439)],  // #D96570
        startPoint: .bottomLeading, endPoint: .topTrailing)
    private static let antigravityGradient = LinearGradient(
        colors: [Color(red: 0.259, green: 0.522, blue: 0.957),
                 Color(red: 0.204, green: 0.659, blue: 0.325),
                 Color(red: 0.984, green: 0.737, blue: 0.016),
                 Color(red: 0.918, green: 0.263, blue: 0.208)],
        startPoint: .leading, endPoint: .trailing)

    var tileBackground: AnyShapeStyle {
        switch self {
        case .claude: AnyShapeStyle(Self.claudeOrange)
        case .higgsfield: AnyShapeStyle(Self.higgsLime)
        case .gemini, .antigravity, .meshy: AnyShapeStyle(Color.white)
        case .codex, .copilot, .grok, .elevenlabs, .flow: AnyShapeStyle(Color.black)
        }
    }

    var glyphStyle: AnyShapeStyle {
        switch self {
        case .gemini: AnyShapeStyle(Self.geminiGradient)
        case .antigravity: AnyShapeStyle(Self.antigravityGradient)
        case .higgsfield: AnyShapeStyle(Color.black)
        default: AnyShapeStyle(Color.white)
        }
    }

    /// Optical sizing: each mark has different visual weight inside its box.
    var glyphInset: CGFloat {
        switch self {
        case .elevenlabs: 0.24
        case .gemini, .claude: 0.18
        case .higgsfield: 0.16
        case .meshy: 0.14
        default: 0.2
        }
    }

    /// Tint for the bare mark.
    var markStyle: AnyShapeStyle {
        switch self {
        case .claude: AnyShapeStyle(Self.claudeOrange)
        case .gemini: AnyShapeStyle(Self.geminiGradient)
        case .antigravity: AnyShapeStyle(Self.antigravityGradient)
        default: AnyShapeStyle(.primary)
        }
    }
}
