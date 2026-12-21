import SwiftUI
import TrueSightCore
import TrueSightUI

/// The widget's type scale, spacing and status hues, built from `TrueSightCore` tokens.
///
/// Nothing here is smaller than the 11 pt widget floor. `TrueSightUI`'s status style is internal and its
/// agent row is a two-line, 44 pt row that a Medium widget cannot fit four of, so the widget repeats
/// the two-hue split of the design system here and composes everything else from `TrueSightUI`.
enum WidgetStyle {
    static let heading = TrueSightTypography.sans(11, weight: .medium)
    static let rowName = TrueSightTypography.sans(12, weight: .medium)
    /// The Small widget's one agent is the whole point of that size, so its name sits a step above
    /// the status and provenance lines under it.
    static let heroName = TrueSightTypography.sans(13, weight: .medium)
    static let rowValue = TrueSightTypography.sans(11)
    static let meta = TrueSightTypography.widgetMeta
    static let readout = TrueSightTypography.readoutL
    static let readoutTracking = TrueSightTypography.displayTracking(forSize: 28)
    static let balanceName = TrueSightTypography.sans(11)
    static let balanceAmount = TrueSightTypography.sans(12, weight: .medium)

    static let rowSpacing: CGFloat = 5
    /// The Medium layout is the tight one: four rows, balances and the freshness caption at 158 pt.
    static let compactSpacing: CGFloat = 2
    static let fuseWidth: CGFloat = 60
    /// The status column is at least this wide: 92 pt fits every state word and a stalled timer up to
    /// three-digit hours at 11 pt, and a longer timer widens the column when the row has room.
    static let valueWidth: CGFloat = 92
    static let miniFuseLength: CGFloat = 34
    static let miniFuseWidth: CGFloat = 10
    static let skeletonOpacity: Double = 0.12
    static let skeletonOpacityIncreasedContrast: Double = 0.24
    static let maxLargeRows = 5

    /// Waiting owns amber, stalled owns coral, failed owns red, finished owns green.
    static func statusColor(for status: AgentStatus, scheme: ColorScheme, contrast: ColorSchemeContrast) -> Color {
        switch status {
        case .waitingForYou:
            TrueSightColors.caution(for: scheme)
        case .stalled:
            TrueSightColors.alert(for: scheme)
        case .failed:
            TrueSightColors.danger(for: scheme)
        case .finished:
            TrueSightColors.green(for: scheme)
        case .working:
            TrueSightInk.primary(for: scheme)
        case .compacting, .cancelled, .inactive, .noSignal:
            TrueSightInk.secondary(for: scheme, contrast: contrast)
        case .idle:
            TrueSightInk.tertiary(for: scheme, contrast: contrast)
        }
    }

    /// Coral when something has stalled, orange when agents are only waiting.
    static func attentionColor(workspaces: [WorkspaceSession], scheme: ColorScheme) -> Color {
        let hasStalled = workspaces.contains { workspace in
            workspace.orchestrator.status.isStalled || workspace.workers.contains { $0.status.isStalled }
        }
        return hasStalled ? TrueSightColors.alert(for: scheme) : TrueSightColors.caution(for: scheme)
    }

    /// The placeholder is the only surface that has no text to carry contrast, so it steps its
    /// own fill up instead of relying on a label.
    static func skeletonFill(for scheme: ColorScheme, contrast: ColorSchemeContrast) -> Color {
        TrueSightInk.primary(for: scheme).opacity(
            contrast == .increased ? skeletonOpacityIncreasedContrast : skeletonOpacity
        )
    }

    static func contrast(_ appearance: TrueSightAppearance?, system: ColorSchemeContrast) -> ColorSchemeContrast {
        appearance?.contrast ?? system
    }

    static func reduceMotion(_ appearance: TrueSightAppearance?, system: Bool) -> Bool {
        appearance?.reduceMotion ?? system
    }
}

extension AgentStatus {
    var isStalled: Bool {
        if case .stalled = self { return true }
        return false
    }
}
