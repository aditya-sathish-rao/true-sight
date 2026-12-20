import SurgeCore
import SwiftUI

/// One agent or sub-agent row: state symbol, name and value on the first line, provider, Fuse and
/// context label on the second. The whole row is a single VoiceOver element.
public struct AgentRow: View {
    private let presentation: AgentRowPresentation
    private let onJumpToWindow: (() -> Void)?
    private let navigationLabel: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.surgeAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast { SurgeAccessibility.contrast(appearance, system: systemContrast) }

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
        VStack(alignment: .leading, spacing: SurgeSpacing.space1) {
            firstLine
            secondLine
            statusLine
        }
        .padding(.leading, indent + horizontalInset)
        .padding(.trailing, trailingInset)
        .padding(.vertical, SurgeSpacing.space1)
        .frame(minHeight: SurgeUIStyle.rowMinHeight, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if let tint {
                RoundedRectangle(cornerRadius: SurgeRadius.row).fill(tint)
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
        SurgeUIStatusStyle.tint(for: presentation.status, scheme: colorScheme)
    }

    private var showsJumpButton: Bool {
        guard onJumpToWindow != nil else { return false }
        return presentation.status.needsYou
    }

    private var horizontalInset: CGFloat {
        tint == nil ? 0 : SurgeSpacing.space2
    }

    private var trailingInset: CGFloat {
        horizontalInset + (showsJumpButton ? SurgeUIStyle.jumpButtonHitSize + SurgeSpacing.space1 : 0)
    }

    @ViewBuilder
    private var jumpToWindowButton: some View {
        if showsJumpButton, let onJumpToWindow {
            Button(action: onJumpToWindow) {
                Image(systemName: "arrow.up.forward.app")
                    .font(SurgeUIFont.rowMeta)
                    .foregroundStyle(
                        SurgeUIStatusStyle.color(
                            for: presentation.status,
                            scheme: colorScheme,
                            contrast: contrastLevel
                        )
                    )
                    .frame(width: SurgeUIStyle.jumpButtonHitSize, height: SurgeUIStyle.jumpButtonHitSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(navigationLabel)
            .accessibilityLabel("\(navigationLabel), \(presentation.modelName)")
            .padding(.trailing, horizontalInset)
        }
    }

    private var firstLine: some View {
        HStack(spacing: SurgeSpacing.space1) {
            Image(systemName: presentation.stateSymbol)
                .font(SurgeUIFont.rowMeta)
                .foregroundStyle(
                    SurgeUIStatusStyle.color(
                        for: presentation.status,
                        scheme: colorScheme,
                        contrast: contrastLevel
                    )
                )
            Text(presentation.modelName)
                .font(SurgeUIFont.rowName)
                .foregroundStyle(SurgeInk.primary(for: colorScheme))
                .lineLimit(1)
                .layoutPriority(1)
            if let harnessText = presentation.harnessText {
                harnessBadge(harnessText)
            }
            Spacer(minLength: SurgeSpacing.space1)
        }
    }

    /// The state word and its elapsed time get a full-width line of their own so they are never
    /// truncated by the model name, harness badge or jump control.
    private var statusLine: some View {
        Text(presentation.trailingText)
            .font(SurgeUIFont.rowValue)
            .foregroundStyle(SurgeInk.secondary(for: colorScheme, contrast: contrastLevel))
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
                .font(SurgeTypography.label)
                .foregroundStyle(SurgeInk.secondary(for: colorScheme, contrast: contrastLevel))
                .lineLimit(1)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 1.5)
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .background(
            SurgeInk.primary(for: colorScheme).opacity(SurgeUIStyle.controlFillOpacity),
            in: Capsule()
        )
        .overlay {
            if contrastLevel == .increased {
                Capsule()
                    .strokeBorder(
                        SurgeColors.hairline(for: colorScheme, contrast: .increased),
                        lineWidth: SurgeUIStyle.contrastOutlineWidth
                    )
            }
        }
    }

    private var resolvedHarnessKind: HarnessIdentity.Kind? {
        guard let harnessText = presentation.harnessText else { return nil }
        return HarnessIdentity.Kind.allCases.first { $0.name == harnessText }
    }

    private var secondLine: some View {
        HStack(spacing: SurgeSpacing.space2) {
            HStack(spacing: SurgeSpacing.space1) {
                BrandIcon(
                    brand: BrandKind.resolve(
                        modelName: presentation.modelName,
                        provider: presentation.provider,
                        harness: resolvedHarnessKind
                    ),
                    size: BrandIcon.defaultSize
                )
                Text(presentation.provider.name)
                    .font(SurgeUIFont.rowMeta)
                    .foregroundStyle(SurgeInk.secondary(for: colorScheme, contrast: contrastLevel))
                    .lineLimit(1)
            }
            .frame(width: SurgeUIStyle.providerColumnWidth, alignment: .leading)
            Fuse(presentation.fuse)
            HStack(spacing: SurgeSpacing.space1) {
                if let ratio = presentation.fuse.fillRatio, let level = presentation.fuse.level {
                    ContextGaugeIcon(ratio: ratio, level: level, size: BrandIcon.defaultSize)
                }
                Text(presentation.fuse.contextLabel)
                    .font(SurgeUIFont.rowMeta)
                    .foregroundStyle(SurgeInk.secondary(for: colorScheme, contrast: contrastLevel))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(width: SurgeUIStyle.contextLabelWidth, alignment: .leading)
        }
    }

    private var indent: CGFloat {
        switch presentation.kind {
        case .agent: 0
        case .subAgent: SurgeUIStyle.subAgentIndent
        }
    }

    /// The sub-agent connector is a hairline through the indent, dimmed to the secondary text colour.
    @ViewBuilder
    private var connector: some View {
        if case .subAgent = presentation.kind {
            Rectangle()
                .fill(SurgeInk.secondary(for: colorScheme, contrast: contrastLevel))
                .frame(width: SurgeUIStyle.connectionWidth)
                .offset(x: SurgeUIStyle.subAgentIndent / 2)
                .accessibilityHidden(true)
        }
    }
}
