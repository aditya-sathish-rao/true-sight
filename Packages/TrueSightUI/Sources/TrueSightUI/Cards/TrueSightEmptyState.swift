import SwiftUI
import TrueSightCore

/// The popover's empty state: the prompt in mono, then the next step, always on screen.
public struct TrueSightEmptyState: View {
    public static let prompt = "> no agents running_"
    public static let title = "No agents running"
    public static let detail = "Start Claude Code, or point workers at 127.0.0.1:8899."
    public static let accessibilityLabel = "No agents running. Start Claude Code, or point workers at 127.0.0.1:8899."

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast {
        TrueSightAccessibility.contrast(appearance, system: systemContrast)
    }

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.space2) {
            Text(Self.prompt)
                .font(TrueSightUIFont.emptyPrompt)
                .foregroundStyle(TrueSightInk.primary(for: colorScheme))
            Text(Self.detail)
                .font(TrueSightUIFont.emptyDetail)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel)
    }
}
