import SwiftUI
import TrueSightCore
import TrueSightUI

/// The Spend tab: the 14-day daily spend chart, today by provider, then balances.
///
/// Every number carries its label: actual where a provider reports the cost, derived from a
/// balance drop for DeepSeek, and estimated everywhere else.
struct SpendTab: View {
    let model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast

    var body: some View {
        VStack(spacing: TrueSightSpacing.cardGap) {
            TrueSightCard {
                DailySpendChart(
                    days: model.dailySpend,
                    range: .fourteenDays,
                    source: model.todaySpendSource
                )
            }
            TrueSightCard {
                SpendByProviderBar(
                    shares: SpendShares.make(for: model.todaySpendPoint, source: model.todaySpendSource)
                )
            }
            TrueSightCard {
                VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
                    TrueSightSectionLabel("How spend is counted")
                    Text(
                        "Provider reported is the bill the provider itself sent. Harness reported is "
                            + "the harness's own total at list prices. Balance derived is a drop in the "
                            + "account's balance. Quota window is burn against a subscription window. "
                            + "Estimated is worked out locally from the model's published rates."
                    )
                    .font(TrueSightTypography.meta)
                    .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: systemContrast))
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !model.balances.isEmpty {
                BalancesCard(balances: model.balances, now: model.now)
            }
        }
    }
}
