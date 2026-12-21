import SwiftUI
import TrueSightCore

/// Sizes and opacities the design system specifies but `TrueSightCore` does not expose as tokens.
///
/// Every colour here is built from a `TrueSightCore` token. The values that are not in `TrueSightCore` come
/// from the design system's layout, Fuse and component sections.
enum TrueSightUIStyle {
    static let rowMinHeight: CGFloat = 44
    static let subAgentIndent: CGFloat = 16
    static let providerColumnWidth: CGFloat = 78
    static let connectionWidth: CGFloat = 1
    static let notchWidth: CGFloat = 1.5
    static let notchPositions: [Double] = [
        TrueSightThresholds.contextHighRatio,
        TrueSightThresholds.contextNearLimitRatio,
    ]

    /// Primary ink at 14 percent, the Fuse track from the design system.
    static func fuseTrack(for scheme: ColorScheme) -> Color {
        TrueSightInk.primary(for: scheme).opacity(0.14)
    }
    /// The notches are cut in the card colour.
    static func notch(for scheme: ColorScheme) -> Color {
        TrueSightColors.card(for: scheme)
    }
    /// White at 16 percent behind a row that needs you is the design's status tint.
    static let rowTintOpacity: Double = 0.16

    static let hatchSpacing: CGFloat = 5
    static let hatchLineWidth: CGFloat = 2
    static let hatchWashOpacity: Double = 0.18

    static let fuseAnimationDuration: TimeInterval = 0.3
    static let tabAnimationDuration: TimeInterval = 0.26
    static let tabAnimationBounce: Double = 0.35
    static let tabPadding: CGFloat = 3
    static let tabContentHeight: CGFloat = 22
    /// White at 10 percent: the pill tab track and an unselected chip.
    static let controlFillOpacity: Double = 0.10
    static let contrastOutlineWidth: CGFloat = 1
    static let sectionLabelTracking: CGFloat = 0.1

    static let chipHorizontalPadding: CGFloat = 8
    static let jumpButtonHitSize: CGFloat = 28

    static let chartBarWidth: CGFloat = 12
    static let chartBarGap: CGFloat = 1.5
    static let chartCornerRadius: CGFloat = 6
    static let chartTodayOpacity: Double = 1
    static let chartPastOpacity: Double = 0.7
    static let chartGridOpacity: Double = 0.15
    static let chartTickOpacity: Double = 0.55
    static let throughputChartHeight: CGFloat = 78
    static let chartPointSize: CGFloat = 24
    static let spendChartHeight: CGFloat = 96
    static let proportionalBarHeight: CGFloat = 12
    static let proportionalBarRadius: CGFloat = 3
    static let tokenColumnWidth: CGFloat = 40
    static let usageNameWidth: CGFloat = 148
    static let contextLabelWidth: CGFloat = 92
    static let percentColumnWidth: CGFloat = 36

    static let providerDotSize: CGFloat = 6
    static let legendDotSize: CGFloat = 7
}

/// Named type roles for the views in this package, built from `TrueSightCore`'s typography tokens.
///
/// Views never name a font directly. The roles follow the design system's type scale: Body 13,
/// Callout 12, Subheadline 11, Label 10, and Light readouts at 22 and above.
enum TrueSightUIFont {
    static let rowName = TrueSightTypography.sans(13, weight: .medium)
    static let rowValue = TrueSightTypography.sans(12)
    static let rowMeta = TrueSightTypography.meta
    static let sectionLabel = TrueSightTypography.label
    static let widgetSectionLabel = TrueSightTypography.sans(11, weight: .medium)
    static let tabLabel = TrueSightTypography.sans(12)
    static let tabLabelSelected = TrueSightTypography.sans(12, weight: .medium)
    static let chipLabel = TrueSightTypography.sans(11, weight: .medium)
    static let chartHeadline = TrueSightTypography.readoutL
    static let chartHeadlineCompact = TrueSightTypography.readoutM
    static let chartCaption = TrueSightTypography.meta
    static let chartAxis = TrueSightTypography.label
    static let chartAxisWidget = TrueSightTypography.widgetMeta
    static let balanceAmount = TrueSightTypography.title
    static let balanceName = TrueSightTypography.body
    static let balanceQualifier = TrueSightTypography.meta
    /// Why a balance is missing is prose, so it takes the sans caption rather than the mono path style.
    static let balanceReason = TrueSightTypography.meta
    static let balanceCaption = TrueSightTypography.path
    static let emptyPrompt = TrueSightTypography.mono(13)
    static let emptyDetail = TrueSightTypography.body
}

/// The single place a status hue reaches a view.
enum TrueSightUIStatusStyle {
    /// Waiting owns amber, stalled owns coral, failed owns red, finished owns green. Working and
    /// quiet states use neutral ink.
    static func color(for status: AgentStatus, scheme: ColorScheme, contrast: ColorSchemeContrast) -> Color {
        switch status {
        case .waitingForYou:
            TrueSightColors.caution(for: scheme)
        case .stalled:
            TrueSightColors.alert(for: scheme)
        case .failed:
            TrueSightColors.danger(for: scheme)
        case .finished:
            TrueSightColors.green(for: scheme)
        case .compacting, .cancelled, .inactive, .noSignal:
            TrueSightInk.secondary(for: scheme, contrast: contrast)
        case .idle:
            TrueSightInk.tertiary(for: scheme, contrast: contrast)
        case .working:
            TrueSightInk.primary(for: scheme)
        }
    }

    static func tint(for status: AgentStatus, scheme: ColorScheme) -> Color? {
        switch status {
        case .waitingForYou:
            TrueSightColors.caution(for: scheme).opacity(TrueSightUIStyle.rowTintOpacity)
        case .stalled:
            TrueSightColors.alert(for: scheme).opacity(TrueSightUIStyle.rowTintOpacity)
        case .failed:
            TrueSightColors.danger(for: scheme).opacity(TrueSightUIStyle.rowTintOpacity)
        default:
            nil
        }
    }
}
