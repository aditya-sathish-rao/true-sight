import SwiftUI
import TrueSightCore
import TrueSightUI

/// The widget's header: the title on the left, and either how many agents need you or the calm line.
struct WidgetHeaderRow: View {
    let title: String
    let needsYou: Int
    let attentionColor: Color
    /// What the right side says when nothing needs you. The Small widget counts its agents, and a
    /// widget with no data at all says nothing rather than claiming every agent is working.
    var calmTrailing: String? = WidgetHeader.attention(needing: 0)
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast { WidgetStyle.contrast(appearance, system: systemContrast) }
    private var reduceMotion: Bool { WidgetStyle.reduceMotion(appearance, system: systemReduceMotion) }

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .font(WidgetStyle.heading)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                .lineLimit(1)
            Spacer(minLength: 4)
            if needsYou > 0 {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(TrueSightTypography.sans(11))
                    .foregroundStyle(attentionColor)
                    .accessibilityHidden(true)
                Text(WidgetHeader.attention(needing: needsYou))
                    .font(WidgetStyle.heading)
                    .foregroundStyle(attentionColor)
                    .contentTransition(reduceMotion ? .identity : .numericText())
            } else if let calmTrailing {
                Text(calmTrailing)
                    .font(WidgetStyle.heading)
                    .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// The freshness caption. It only exists once the snapshot is more than five minutes old.
struct WidgetFreshnessCaption: View {
    let generatedAt: Date
    let now: Date
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast { WidgetStyle.contrast(appearance, system: systemContrast) }

    var body: some View {
        if let caption = WidgetFreshness.caption(generatedAt: generatedAt, now: now) {
            Text(caption)
                .font(WidgetStyle.meta)
                .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
                .lineLimit(1)
                .accessibilityLabel(
                    WidgetFreshness.spokenCaption(generatedAt: generatedAt, now: now) ?? caption
                )
        }
    }
}

/// One line of account balances: provider dot, provider name, amount, and the Low or Empty word.
/// Balances are never summed; each account shows what it reports (PRD 7.2).
struct WidgetBalancesRow: View {
    let balances: [AccountBalance]
    let now: Date
    var limit: Int = 3
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast { WidgetStyle.contrast(appearance, system: systemContrast) }
    private var reduceMotion: Bool { WidgetStyle.reduceMotion(appearance, system: systemReduceMotion) }

    var body: some View {
        HStack(spacing: TrueSightSpacing.space2) {
            ForEach(WidgetBalances.visible(balances, limit: limit)) { balance in
                row(BalancePresentation(balance: balance, now: now))
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }

    private func row(_ presentation: BalancePresentation) -> some View {
        HStack(spacing: 3) {
            ProviderDot(provider: presentation.provider, size: 6)
            Text(presentation.providerName)
                .font(WidgetStyle.balanceName)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
            Text(presentation.amountText)
                .font(WidgetStyle.balanceAmount)
                .foregroundStyle(
                    presentation.isUnavailable
                        ? TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel)
                        : TrueSightInk.primary(for: colorScheme)
                )
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
            if let qualifier = presentation.qualifier {
                Text(qualifier)
                    .font(WidgetStyle.meta)
                    .foregroundStyle(
                        presentation.qualifierColor(for: colorScheme)
                            ?? TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel)
                    )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
    }
}
