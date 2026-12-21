import SwiftUI
import TrueSightCore

extension EnvironmentValues {
    @Entry public var trueSightGlassCards = false
}
public struct TrueSightCard<Content: View>: View {
    private let content: Content
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.trueSightGlassCards) private var glassCards

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    @ViewBuilder
    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: TrueSightRadius.card)
        if #available(macOS 26, *), glassCards {
            paddedContent.glassEffect(.regular, in: shape)
        } else {
            paddedContent.background(TrueSightColors.card(for: colorScheme), in: shape)
        }
    }

    private var paddedContent: some View {
        content
            .padding(TrueSightSpacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small uppercase section header. Uppercase is reserved for section labels.
public struct TrueSightSectionLabel: View {
    private let text: String
    private let isWidget: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast {
        TrueSightAccessibility.contrast(appearance, system: systemContrast)
    }

    public init(_ text: String, isWidget: Bool = false) {
        self.text = text
        self.isWidget = isWidget
    }

    public var body: some View {
        Text(text.uppercased())
            .font(isWidget ? TrueSightUIFont.widgetSectionLabel : TrueSightUIFont.sectionLabel)
            .tracking(TrueSightUIStyle.sectionLabelTracking)
            .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
            .accessibilityAddTraits(.isHeader)
    }
}
