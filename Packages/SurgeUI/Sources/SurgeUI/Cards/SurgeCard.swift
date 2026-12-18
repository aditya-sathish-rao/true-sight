import SurgeCore
import SwiftUI

extension EnvironmentValues {
    @Entry public var surgeGlassCards = false
}
public struct SurgeCard<Content: View>: View {
    private let content: Content
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.surgeGlassCards) private var glassCards

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    @ViewBuilder
    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: SurgeRadius.card)
        if #available(macOS 26, *), glassCards {
            paddedContent.glassEffect(.regular, in: shape)
        } else {
            paddedContent.background(SurgeColors.card(for: colorScheme), in: shape)
        }
    }

    private var paddedContent: some View {
        content
            .padding(SurgeSpacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small uppercase section header. Uppercase is reserved for section labels.
public struct SurgeSectionLabel: View {
    private let text: String
    private let isWidget: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.surgeAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast { SurgeAccessibility.contrast(appearance, system: systemContrast) }

    public init(_ text: String, isWidget: Bool = false) {
        self.text = text
        self.isWidget = isWidget
    }

    public var body: some View {
        Text(text.uppercased())
            .font(isWidget ? SurgeUIFont.widgetSectionLabel : SurgeUIFont.sectionLabel)
            .tracking(SurgeUIStyle.sectionLabelTracking)
            .foregroundStyle(SurgeInk.tertiary(for: colorScheme, contrast: contrastLevel))
            .accessibilityAddTraits(.isHeader)
    }
}
