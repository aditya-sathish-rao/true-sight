import SwiftUI
import TrueSightCore

/// One agent or sub-agent row: state symbol, name and value on the first line, provider, Fuse and
/// context label on the second. The whole row is a single VoiceOver element.
public struct AgentRow: View {
    private let presentation: AgentRowPresentation
    private let onJumpToWindow: (() -> Void)?
    private let navigationLabel: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast {
        TrueSightAccessibility.contrast(appearance, system: systemContrast)
    }

    public init(
        _ presentation: AgentRowPresentation,
        onJumpToWindow: (() -> Void)? = nil,
        navigationLabel: String = "Open App"
    ) {
        self.presentation = presentation
        self.onJumpToWindow = onJumpToWindow
        self.navigationLabel = navigationLabel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
            firstLine
            secondLine
            statusLine
        }
        .padding(.leading, indent + horizontalInset)
        .padding(.trailing, trailingInset)
        .padding(.vertical, TrueSightSpacing.space1)
        .frame(minHeight: TrueSightUIStyle.rowMinHeight, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if let tint {
                RoundedRectangle(cornerRadius: TrueSightRadius.row).fill(tint)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
        .overlay(alignment: .leading) {
            connector
        }
        .overlay(alignment: .trailing) {
            jumpToWindowButton
        }
    }

    private var tint: Color? {
        TrueSightUIStatusStyle.tint(for: presentation.status, scheme: colorScheme)
    }

    private var showsJumpButton: Bool {
        onJumpToWindow != nil
    }

    private var horizontalInset: CGFloat {
        tint == nil ? 0 : TrueSightSpacing.space2
    }

    private var trailingInset: CGFloat {
        horizontalInset + (showsJumpButton ? TrueSightUIStyle.jumpButtonHitSize + TrueSightSpacing.space1 : 0)
    }

    @ViewBuilder
    private var jumpToWindowButton: some View {
        if showsJumpButton, let onJumpToWindow {
            Button(action: onJumpToWindow) {
                Image(systemName: "arrow.up.forward.app")
                    .font(TrueSightUIFont.rowMeta)
                    .foregroundStyle(
                        TrueSightUIStatusStyle.color(
                            for: presentation.status,
                            scheme: colorScheme,
                            contrast: contrastLevel
                        )
                    )
                    .frame(width: TrueSightUIStyle.jumpButtonHitSize, height: TrueSightUIStyle.jumpButtonHitSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(navigationLabel)
            .accessibilityLabel("\(navigationLabel), \(presentation.modelName)")
            .padding(.trailing, horizontalInset)
        }
    }

    private var firstLine: some View {
        HStack(spacing: TrueSightSpacing.space1) {
            Image(systemName: presentation.stateSymbol)
                .font(TrueSightUIFont.rowMeta)
                .foregroundStyle(
                    TrueSightUIStatusStyle.color(
                        for: presentation.status,
                        scheme: colorScheme,
                        contrast: contrastLevel
                    )
                )
            Text(presentation.modelName)
                .font(TrueSightUIFont.rowName)
                .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                .lineLimit(1)
                .layoutPriority(1)
            if let harnessText = presentation.harnessText {
                harnessBadge(harnessText)
            }
            Spacer(minLength: TrueSightSpacing.space1)
        }
    }

    /// The state word and its elapsed time get a full-width line of their own so they are never
    /// truncated by the model name, harness badge or jump control.
    private var statusLine: some View {
        Text(presentation.trailingText)
            .font(TrueSightUIFont.rowValue)
            .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func harnessBadge(_ title: String) -> some View {
        HStack(spacing: 3) {
            if let kind = resolvedHarnessKind {
                HarnessIcon(kind: kind)
            }
            Text(title)
                .font(TrueSightTypography.label)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                .lineLimit(1)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 1.5)
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .background(
            TrueSightInk.primary(for: colorScheme).opacity(TrueSightUIStyle.controlFillOpacity),
            in: Capsule()
        )
        .overlay {
            if contrastLevel == .increased {
                Capsule()
                    .strokeBorder(
                        TrueSightColors.hairline(for: colorScheme, contrast: .increased),
                        lineWidth: TrueSightUIStyle.contrastOutlineWidth
                    )
            }
        }
    }

    private var resolvedHarnessKind: HarnessIdentity.Kind? {
        guard let harnessText = presentation.harnessText else { return nil }
        return HarnessIdentity.Kind.allCases.first { $0.name == harnessText }
    }

    private var secondLine: some View {
        HStack(spacing: TrueSightSpacing.space2) {
            HStack(spacing: TrueSightSpacing.space1) {
                BrandIcon(
                    brand: BrandKind.resolve(
                        modelName: presentation.modelName,
                        provider: presentation.provider,
                        harness: resolvedHarnessKind
                    ),
                    size: BrandIcon.defaultSize
                )
                Text(presentation.provider.name)
                    .font(TrueSightUIFont.rowMeta)
                    .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                    .lineLimit(1)
            }
            .frame(width: TrueSightUIStyle.providerColumnWidth, alignment: .leading)
            Fuse(presentation.fuse)
            HStack(spacing: TrueSightSpacing.space1) {
                if let ratio = presentation.fuse.fillRatio, let level = presentation.fuse.level {
                    ContextGaugeIcon(ratio: ratio, level: level, size: BrandIcon.defaultSize)
                }
                Text(presentation.fuse.contextLabel)
                    .font(TrueSightUIFont.rowMeta)
                    .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(width: TrueSightUIStyle.contextLabelWidth, alignment: .leading)
        }
    }

    private var indent: CGFloat {
        switch presentation.kind {
        case .agent: 0
        case .subAgent: TrueSightUIStyle.subAgentIndent
        }
    }

    /// The sub-agent connector is a hairline through the indent, dimmed to the secondary text colour.
    @ViewBuilder
    private var connector: some View {
        if case .subAgent = presentation.kind {
            Rectangle()
                .fill(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                .frame(width: TrueSightUIStyle.connectionWidth)
                .offset(x: TrueSightUIStyle.subAgentIndent / 2)
                .accessibilityHidden(true)
        }
    }
}
