import Foundation
import Testing
import TrueSightCore

extension SpendLedgerTests {
    @Test func partialBaselineAfterPurgeRecreateThenFullReplayRebases() {
        var ledger = DailySpendLedger(calendar: calendar)
        ledger.record(
            workspaces: [
                workspace([
                    agent("session-1", provider: "deepseek", cost: 0.05, source: .estimated, countsFromStart: false)
                ])
            ],
            at: now
        )
        ledger.record(workspaces: [], at: now)
        ledger.record(
            workspaces: [
                workspace([
                    agent("session-1", provider: "deepseek", cost: 0.03, source: .estimated, countsFromStart: false)
                ])
            ],
            at: now
        )
        #expect(abs(ledger.todayTotal(at: now) - 0.08) < delta)

        let seed = TrueSightSnapshot(
            generatedAt: now,
            workspaces: [
                workspace([
                    agent("session-1", provider: "deepseek", cost: 0.03, source: .estimated, countsFromStart: false)
                ])
            ],
            balances: [],
            dailySpend: [ledger.todayPoint(at: now)]
        )
        var relaunched = DailySpendLedger(seed: seed, calendar: calendar)
        relaunched.record(
            workspaces: [
                workspace([
                    agent("session-1", provider: "deepseek", cost: 0.55, source: .estimated, countsFromStart: true)
                ])
            ],
            at: now
        )
        #expect(abs(relaunched.todayTotal(at: now) - 0.08) < delta)

        relaunched.record(
            workspaces: [
                workspace([
                    agent("session-1", provider: "deepseek", cost: 0.57, source: .estimated, countsFromStart: true)
                ])
            ],
            at: now
        )
        #expect(abs(relaunched.todayTotal(at: now) - 0.10) < delta)
    }

    @Test func aLedgerKeepsOnlyTheRetentionWindow() {
        var ledger = DailySpendLedger(calendar: calendar)
        let old = agent("worker-old", provider: "deepseek", cost: 0.02, source: .harnessReported)
        let oldDay = day(-20)
        ledger.record(workspaces: [workspace([old])], at: oldDay)
        #expect(abs(ledger.todayTotal(at: oldDay) - 0.02) < delta)

        ledger.record(workspaces: [], at: now)

        #expect(ledger.todayTotal(at: oldDay) == 0)
        #expect(ledger.lastDays(DailySpendLedger.retentionDays, at: now).count == DailySpendLedger.retentionDays)
    }

    @Test func replayedAgentHoldsSeededCostBaselineUntilNewSpendExceedsIt() {
        let seeded = agent("session-1", provider: "deepseek", cost: 0.50, source: .estimated)
        let seed = TrueSightSnapshot(
            generatedAt: now.addingTimeInterval(-600),
            workspaces: [workspace([seeded])],
            balances: [],
            dailySpend: []
        )
        var ledger = DailySpendLedger(seed: seed, calendar: calendar)

        ledger.record(
            workspaces: [workspace([agent("session-1", provider: "deepseek", cost: 0.10, source: .estimated)])],
            at: now
        )
        #expect(ledger.todayTotal(at: now) == 0)

        ledger.record(
            workspaces: [workspace([agent("session-1", provider: "deepseek", cost: 0.50, source: .estimated)])],
            at: now
        )
        #expect(ledger.todayTotal(at: now) == 0)

        ledger.record(
            workspaces: [workspace([agent("session-1", provider: "deepseek", cost: 0.60, source: .estimated)])],
            at: now
        )
        #expect(abs(ledger.todayTotal(at: now) - 0.10) < delta)
    }

    @Test func spendAfterDisplayPurgeAndRecreateIsBooked() {
        var ledger = DailySpendLedger(calendar: calendar)
        ledger.record(
            workspaces: [workspace([agent("session-1", provider: "deepseek", cost: 0.50, source: .estimated)])],
            at: now
        )
        ledger.record(workspaces: [], at: now)
        ledger.record(
            workspaces: [workspace([agent("session-1", provider: "deepseek", cost: 0.05, source: .estimated)])],
            at: now
        )

        #expect(abs(ledger.todayTotal(at: now) - 0.55) < delta)
    }

    @Test func relaunchWithinTenMinutesRebasesFullReplayOverPartialCostBaseline() {
        let partial = agent(
            "session-1",
            provider: "deepseek",
            cost: 0.05,
            source: .estimated,
            countsFromStart: false
        )
        let seed = TrueSightSnapshot(
            generatedAt: now.addingTimeInterval(-300),
            workspaces: [workspace([partial])],
            balances: [],
            dailySpend: [DailySpendPoint(date: now, spendByProvider: ["deepseek": 0.05])]
        )
        var ledger = DailySpendLedger(seed: seed, calendar: calendar)

        ledger.record(
            workspaces: [
                workspace([
                    agent("session-1", provider: "deepseek", cost: 0.55, source: .estimated, countsFromStart: true)
                ])
            ],
            at: now
        )
        #expect(abs(ledger.todayTotal(at: now) - 0.05) < delta)

        ledger.record(
            workspaces: [
                workspace([
                    agent("session-1", provider: "deepseek", cost: 0.57, source: .estimated, countsFromStart: true)
                ])
            ],
            at: now
        )
        #expect(abs(ledger.todayTotal(at: now) - 0.07) < delta)
    }

    private func replayingAgent(_ cost: Double, isReplaying: Bool) -> AgentNode {
        agent(
            "session-1",
            provider: "deepseek",
            cost: cost,
            source: .estimated,
            countsFromStart: true,
            isReplaying: isReplaying
        )
    }

    @Test func relaunchIncrementalReplaySeriesRebasesOnlyWhenReplayCompletes() {
        let partial = agent(
            "session-1",
            provider: "deepseek",
            cost: 0.05,
            source: .estimated,
            countsFromStart: false
        )
        let seed = TrueSightSnapshot(
            generatedAt: now.addingTimeInterval(-300),
            workspaces: [workspace([partial])],
            balances: [],
            dailySpend: [DailySpendPoint(date: now, spendByProvider: ["deepseek": 0.05])]
        )
        var ledger = DailySpendLedger(seed: seed, calendar: calendar)

        ledger.record(workspaces: [workspace([replayingAgent(0, isReplaying: true)])], at: now)
        #expect(abs(ledger.todayTotal(at: now) - 0.05) < delta)

        ledger.record(workspaces: [workspace([replayingAgent(0.10, isReplaying: true)])], at: now)
        #expect(abs(ledger.todayTotal(at: now) - 0.05) < delta)

        ledger.record(workspaces: [workspace([replayingAgent(0.55, isReplaying: false)])], at: now)
        #expect(abs(ledger.todayTotal(at: now) - 0.05) < delta)

        ledger.record(workspaces: [workspace([replayingAgent(0.57, isReplaying: false)])], at: now)
        #expect(abs(ledger.todayTotal(at: now) - 0.07) < delta)
    }

}
