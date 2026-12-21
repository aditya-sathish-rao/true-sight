import Foundation
import Testing
import TrueSightCore

struct FormattingTests {
    private let now = TrueSightFixtures.referenceDate

    @Test func costUsesUSDDollars() {
        #expect(TrueSightFormatting.cost(1.42) == "$1.42")
        #expect(TrueSightFormatting.cost(12.4) == "$12.40")
    }

    @Test func contextPercentRoundsAndClamps() {
        #expect(TrueSightFormatting.percent(0.705) == "71%")
        #expect(TrueSightFormatting.percent(-0.2) == "0%")
        #expect(TrueSightFormatting.percent(1.4) == "100%")
    }

    @Test func tokenRateRoundsToWholeTokens() {
        #expect(TrueSightFormatting.tokenRate(411.6) == "412 tok/s")
        #expect(TrueSightFormatting.tokenRate(-3) == "0 tok/s")
    }

    @Test func durationsReadTheWayTheDesignFileSpecifies() {
        #expect(TrueSightFormatting.duration(since: now.addingTimeInterval(-42), now: now) == "42s")
        #expect(TrueSightFormatting.duration(since: now.addingTimeInterval(-240), now: now) == "4m")
        #expect(TrueSightFormatting.duration(since: now.addingTimeInterval(-194), now: now) == "3m 14s")
        #expect(TrueSightFormatting.duration(since: now.addingTimeInterval(-7_200), now: now) == "2h 0m")
        #expect(TrueSightFormatting.minutesDuration(since: now.addingTimeInterval(-2_520), now: now) == "42m")
    }

    @Test func statusWordsCarryNoElapsedTime() {
        #expect(TrueSightFormatting.statusWord(.working) == "Working")
        #expect(TrueSightFormatting.statusWord(.waitingForYou) == "Waiting for you")
        #expect(TrueSightFormatting.statusWord(.compacting) == "Compacting")
        #expect(TrueSightFormatting.statusWord(.noSignal) == "No signal")
        #expect(TrueSightFormatting.statusWord(.stalled(since: now.addingTimeInterval(-194))) == "Stalled")
        #expect(TrueSightFormatting.statusWord(.idle(since: now.addingTimeInterval(-240))) == "Idle")
        #expect(TrueSightFormatting.statusWord(.inactive(since: nil)) == "Inactive")
    }

    @Test func statusLabelsCarryWordsAndElapsedTime() {
        #expect(TrueSightFormatting.statusLabel(.working, now: now) == "Working")
        #expect(TrueSightFormatting.statusLabel(.waitingForYou, now: now) == "Waiting for you")
        #expect(TrueSightFormatting.statusLabel(.compacting, now: now) == "Compacting")
        #expect(TrueSightFormatting.statusLabel(.noSignal, now: now) == "No signal")
        #expect(
            TrueSightFormatting.statusLabel(.stalled(since: now.addingTimeInterval(-194)), now: now)
                == "Stalled 3m 14s"
        )
        #expect(TrueSightFormatting.statusLabel(.idle(since: now.addingTimeInterval(-240)), now: now) == "Idle 4m")
        #expect(
            TrueSightFormatting.statusLabel(
                .inactive(since: nil), now: now, lastActivityAt: now.addingTimeInterval(-2_520))
                == "Inactive · 42m"
        )
        #expect(TrueSightFormatting.statusLabel(.inactive(since: nil), now: now) == "Inactive")
    }

    @Test func balanceLabelDistinguishesLowEmptyAndUnavailable() {
        let low = AccountBalance(provider: "openrouter", amountUSD: 3.20, lastPolledAt: now)
        let empty = AccountBalance(provider: "openrouter", amountUSD: 0.20, lastPolledAt: now)
        let healthy = AccountBalance(provider: "deepseek", amountUSD: 12.40, lastPolledAt: now)
        let unavailable = AccountBalance(provider: "anthropic", amountUSD: nil, lastPolledAt: now)

        #expect(TrueSightFormatting.balanceLabel(low) == "$3.20 · Low")
        #expect(TrueSightFormatting.balanceLabel(empty) == "$0.20 · Empty")
        #expect(TrueSightFormatting.balanceLabel(healthy) == "$12.40")
        #expect(TrueSightFormatting.balanceLabel(unavailable) == "Balance unavailable")
    }

    @Test func menuBarReadoutKeepsTheLabelWithTheNumber() {
        #expect(
            TrueSightFormatting.menuBarReadout(
                orchestrators: 1,
                workers: 2,
                spend: SpendFigure(amountUSD: 1.42, source: .estimated)
            ) == "1 Orch, 2 Workers, $1.42 est.")
        #expect(
            TrueSightFormatting.menuBarReadout(
                orchestrators: 2,
                workers: 1,
                spend: SpendFigure(amountUSD: 0, source: .estimated)
            ) == "2 Orchs, 1 Worker, $0.00 est.")
    }

    @Test func menuBarSummaryReadsThePRDShapeWithoutJargon() {
        #expect(
            TrueSightFormatting.menuBarSummary(
                orchestrators: 1,
                workers: 2,
                spend: SpendFigure(amountUSD: 1.42, source: .estimated)
            ) == "1 Orch, 2 Workers, $1.42")
        #expect(
            TrueSightFormatting.menuBarSummary(
                orchestrators: 2,
                workers: 1,
                spend: SpendFigure(amountUSD: 2.10, source: .balanceDerived)
            ) == "2 Orchs, 1 Worker, $2.10")
    }

    @Test func menuBarSummaryLeavesOutZeroCountsAndUnreportableSpend() {
        #expect(
            TrueSightFormatting.menuBarSummary(
                orchestrators: 4,
                workers: 0,
                spend: SpendFigure(amountUSD: 4.58, source: .providerReported)
            ) == "4 Orchs, $4.58")
        #expect(
            TrueSightFormatting.menuBarSummary(
                orchestrators: 3,
                workers: 0,
                spend: SpendFigure(amountUSD: 0, source: .estimated)
            ) == "3 Orchs, $0.00")
        #expect(
            TrueSightFormatting.menuBarSummary(
                orchestrators: 0,
                workers: 0,
                spend: SpendFigure(amountUSD: 5, source: .providerReported)
            ) == "$5.00")
        #expect(
            TrueSightFormatting.menuBarSummary(
                orchestrators: 0,
                workers: 0,
                spend: SpendFigure(amountUSD: 0, source: .estimated)
            ) == nil)
        #expect(
            TrueSightFormatting.menuBarSummary(
                orchestrators: 0,
                workers: 0,
                spend: SpendFigure(amountUSD: 0.004, source: .estimated)
            ) == nil)
        #expect(
            TrueSightFormatting.menuBarSummary(
                orchestrators: 1,
                workers: 0,
                spend: SpendFigure(amountUSD: 0, source: .unavailable)
            ) == "1 Orch")
    }

    @Test func menuBarSpendAppearsOnlyWhenThereIsSomethingToSay() {
        #expect(
            !TrueSightFormatting.menuBarShowsSpend(
                agentCount: 0,
                spend: SpendFigure(amountUSD: 0, source: .estimated)
            ))
        #expect(
            !TrueSightFormatting.menuBarShowsSpend(
                agentCount: 0,
                spend: SpendFigure(amountUSD: 0.004, source: .estimated)
            ))
        #expect(
            !TrueSightFormatting.menuBarShowsSpend(
                agentCount: 2,
                spend: SpendFigure(amountUSD: 0, source: .unavailable)
            ))
        #expect(
            TrueSightFormatting.menuBarShowsSpend(
                agentCount: 0,
                spend: SpendFigure(amountUSD: 5, source: .providerReported)
            ))
        #expect(
            TrueSightFormatting.menuBarShowsSpend(
                agentCount: 2,
                spend: SpendFigure(amountUSD: 0, source: .estimated)
            ))
    }

    @Test func menuBarRunDescriptionAlwaysSpeaksTheAgentCountAndOneAttentionClause() {
        #expect(TrueSightFormatting.menuBarRunDescription(agentCount: 1, attentionCount: 1) == "1 agent needs you")
        #expect(TrueSightFormatting.menuBarRunDescription(agentCount: 5, attentionCount: 1) == "5 agents, 1 needs you")
        #expect(TrueSightFormatting.menuBarRunDescription(agentCount: 6, attentionCount: 2) == "6 agents, 2 need you")
        #expect(TrueSightFormatting.menuBarRunDescription(agentCount: 5, attentionCount: 0) == "5 agents")
        #expect(TrueSightFormatting.menuBarRunDescription(agentCount: 1, attentionCount: 0) == "1 agent")
        #expect(TrueSightFormatting.menuBarRunDescription(agentCount: 0, attentionCount: 0) == "No agents running")
    }

    @Test func spokenUSDReadsMoneyWithoutPaddedCents() {
        #expect(TrueSightFormatting.spokenUSD(0) == "0 dollars")
        #expect(TrueSightFormatting.spokenUSD(0.01) == "1 cent")
        #expect(TrueSightFormatting.spokenUSD(0.05) == "5 cents")
        #expect(TrueSightFormatting.spokenUSD(1) == "1 dollar")
        #expect(TrueSightFormatting.spokenUSD(16.05) == "16 dollars 5 cents")
        #expect(TrueSightFormatting.spokenUSD(16.91) == "16 dollars 91")
    }
}
