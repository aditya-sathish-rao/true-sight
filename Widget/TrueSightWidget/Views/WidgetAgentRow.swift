import SwiftUI
import TrueSightCore
import TrueSightUI

/// The status half of a row. Stalled and idle agents count up on their own through the system
/// timer, so the label stays honest between timeline reloads (TRD 6.2).
struct WidgetStatusText: View {
    let status: AgentStatus
    let color: Color

    var body: some View {
        text
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
    }

    @ViewBuilder
    private var text: some View {
        switch status {
        case .stalled(let since):
            HStack(spacing: 3) {
                Text(WidgetStatusWording.label(status))
                Text(since, style: .timer)
            }
        case .idle(let since):
            HStack(spacing: 3) {
                Text(WidgetStatusWording.label(status))
                Text(since, style: .timer)
            }
        case .finished(let since):
            HStack(spacing: 3) {
                Text(WidgetStatusWording.label(status))
                Text(since, style: .timer)
            }
        default:
            Text(WidgetStatusWording.label(status))
        }
    }
}

/// One agent or sub-agent on a single row: state symbol, name, Fuse, status. The presentation
/// comes from `TrueSightUI` so the state word, the Fuse and the VoiceOver sentence are the same as the
/// popover's; only the one-line layout is the widget's.
struct WidgetAgentRow: View {
    private let presentation: AgentRowPresentation
    private let fuseWidth: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast { WidgetStyle.contrast(appearance, system: systemContrast) }

    init(reference: WidgetAgentRef, now: Date, fuseWidth: CGFloat = WidgetStyle.fuseWidth) {
        presentation = AgentRowPresentation(reference: reference, now: now)
        self.fuseWidth = fuseWidth
    }

    var body: some View {
        HStack(spacing: WidgetStyle.rowSpacing) {
            if presentation.kind.isSubAgent {
                Image(systemName: "arrow.turn.down.right")
                    .font(TrueSightTypography.sans(11))
                    .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
                    .frame(width: 10, alignment: .center)
                    .accessibilityHidden(true)
            }
            Image(systemName: presentation.stateSymbol)
                .font(TrueSightTypography.sans(11))
                .foregroundStyle(
                    WidgetStyle.statusColor(for: presentation.status, scheme: colorScheme, contrast: contrastLevel)
                )
                .frame(width: 12, alignment: .center)
            Text(presentation.modelName)
                .font(WidgetStyle.rowName)
                .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: WidgetStyle.rowSpacing)
            Fuse(presentation.fuse)
                .frame(width: fuseWidth)
            WidgetStatusText(
                status: presentation.status,
                color: WidgetStyle.statusColor(for: presentation.status, scheme: colorScheme, contrast: contrastLevel)
            )
            .font(WidgetStyle.rowValue)
            .frame(minWidth: WidgetStyle.valueWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
    }
}

extension AgentRowPresentation {
    /// The one mapping from the widget's agent reference to a row, so every size draws the same
    /// state word, Fuse and spoken sentence.
    init(reference: WidgetAgentRef, now: Date) {
        self.init(
            agent: reference.agent,
            workspaceName: reference.workspaceName,
            now: now,
            kind: reference.parentModelName.map {
                .subAgent(parentName: AgentRowPresentation.displayName(forModel: $0))
            } ?? .agent
        )
    }
}

extension AgentRowKind {
    var isSubAgent: Bool {
        if case .subAgent = self { return true }
        return false
    }
}

/// A one-line "└ 2 more agents" style overflow note under a trimmed tree.
struct WidgetOverflowRow: View {
    let text: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast { WidgetStyle.contrast(appearance, system: systemContrast) }

    var body: some View {
        Text(text)
            .font(WidgetStyle.meta)
            .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
            .lineLimit(1)
    }
}
