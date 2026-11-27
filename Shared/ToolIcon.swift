import SwiftUI

/// Brand mark for a tool. Marks are template SVGs (from CodexBar's ProviderIcon set)
/// tinted with the brand's color; black/white brands follow the system appearance.
struct ToolIcon: View {
    let tool: ToolID
    var size: CGFloat = 16

    var body: some View {
        if let name = tool.iconAssetName {
            Image(name)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(tool.brandStyle)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Image(systemName: tool.symbol)
                .font(.system(size: size * 0.8, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

extension ToolID {
    /// Marks: CodexBar's ProviderIcon SVGs; ElevenLabs drawn here; Higgsfield from higgsfield.ai/icon.png.
    var iconAssetName: String? {
        "ProviderIcon-\(rawValue)"
    }

    var brandStyle: AnyShapeStyle {
        switch self {
        case .claude:
            AnyShapeStyle(Color(red: 0.851, green: 0.467, blue: 0.341)) // #D97757
        case .gemini:
            AnyShapeStyle(LinearGradient(
                colors: [Color(red: 0.259, green: 0.522, blue: 0.957),   // #4285F4
                         Color(red: 0.608, green: 0.447, blue: 0.796),   // #9B72CB
                         Color(red: 0.851, green: 0.396, blue: 0.439)],  // #D96570
                startPoint: .bottomLeading, endPoint: .topTrailing))
        case .antigravity:
            AnyShapeStyle(LinearGradient(
                colors: [Color(red: 0.259, green: 0.522, blue: 0.957),   // Google blue
                         Color(red: 0.204, green: 0.659, blue: 0.325),   // green
                         Color(red: 0.984, green: 0.737, blue: 0.016),   // yellow
                         Color(red: 0.918, green: 0.263, blue: 0.208)],  // red
                startPoint: .leading, endPoint: .trailing))
        case .codex, .grok, .elevenlabs, .higgsfield:
            AnyShapeStyle(.primary)
        }
    }
}
