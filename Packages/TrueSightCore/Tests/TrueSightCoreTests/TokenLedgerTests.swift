import Foundation
import Testing
import TrueSightCore

@Suite("Daily token ledger")
struct TokenLedgerTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    private var now: Date { calendar.startOfDay(for: TrueSightFixtures.referenceDate).addingTimeInterval(12 * 3600) }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: now) ?? now
    }

    private func agent(
        _ id: String,
        input: Int = 0,
        output: Int = 0,
        cacheHit: Int = 0,
        countsFromStart: Bool = true
    ) -> AgentNode {
        AgentNode(
            id: id,
            provider: "anthropic",
            modelName: "claude-sonnet",
            status: .working,
            inputTokens: input,
            outputTokens: output,
            cacheHitTokens: cacheHit,
            lastTokenAt: now,
            countsFromStart: countsFromStart
        )
    }

    private func workspace(_ agents: [AgentNode]) -> WorkspaceSession {
        WorkspaceSession(
            projectPath: "/Users/dev/code/true-sight",
            orchestrator: agents[0],
            workers: Array(agents.dropFirst())
        )
    }

    @Test func recordsIncrementalTokensAcrossOrchestratorAndWorkers() {
        var ledger = DailyTokenLedger(calendar: calendar)
        let orchestrator = agent("orch-1", input: 1_000, output: 200, cacheHit: 3_000)
        let worker = agent("worker-1", input: 500, output: 100, cacheHit: 400)

        ledger.record(workspaces: [workspace([orchestrator, worker])], at: now)

        let dayTokens = ledger.dayTokens(at: now)
        #expect(dayTokens.input == 1_500)
        #expect(dayTokens.output == 300)
        #expect(dayTokens.cacheHit == 3_400)
        #expect(dayTokens.total == 5_200)

        // Subsequent poll with only orchestrator increasing books only the delta.
        let updatedOrchestrator = agent("orch-1", input: 1_250, output: 250, cacheHit: 3_000)
        ledger.record(workspaces: [workspace([updatedOrchestrator, worker])], at: now)

        let updatedDay = ledger.dayTokens(at: now)
        #expect(updatedDay.input == 1_750)
        #expect(updatedDay.output == 350)
        #expect(updatedDay.cacheHit == 3_400)
        #expect(updatedDay.total == 5_500)
    }

    @Test func summaryAggregatesTodaySevenDaysAndThirtyDays() {
        var ledger = DailyTokenLedger(calendar: calendar)

        // 20 days ago: 1_000 tokens (in 30-day window, outside 7-day window)
        ledger.record(
            workspaces: [workspace([agent("a-old", input: 1_000)])],
            at: day(-20)
        )
        // 3 days ago: 2_000 tokens (in both 7-day and 30-day windows)
        ledger.record(
            workspaces: [workspace([agent("a-week", input: 1_500, output: 500)])],
            at: day(-3)
        )
        // Today: 500 tokens
        ledger.record(
            workspaces: [workspace([agent("a-today", input: 300, output: 100, cacheHit: 100)])],
            at: now
        )

        let summary = ledger.summary(at: now)
        #expect(summary.today == 500)
        #expect(summary.week == 2_500)
        #expect(summary.month == 3_500)
    }

    @Test func prunesEntriesOlderThanThirtyDays() {
        var ledger = DailyTokenLedger(calendar: calendar)

        ledger.record(
            workspaces: [workspace([agent("expired", input: 9_000)])],
            at: day(-31)
        )
        ledger.record(
            workspaces: [workspace([agent("retained", input: 1_000)])],
            at: now
        )

        #expect(ledger.dayTokens(at: day(-31)).total == 0)
        #expect(ledger.summary(at: now) == TokenSummary(today: 1_000, week: 1_000, month: 1_000))
    }

    @Test func resumedSessionStartingAtEOFBooksItsNewTurns() {
        var ledger = DailyTokenLedger(calendar: calendar)
        ledger.record(workspaces: [workspace([agent("session-1", input: 1_000)])], at: day(-1))

        ledger.record(
            workspaces: [workspace([agent("session-1", input: 500, countsFromStart: false)])],
            at: now
        )

        #expect(ledger.dayTokens(at: day(-1)).total == 1_000)
        #expect(ledger.dayTokens(at: now).total == 500)
    }

    @Test func replayedSessionHoldsItsPersistedBaselineUntilNewTokensExceedIt() {
        var ledger = DailyTokenLedger(calendar: calendar)
        ledger.record(workspaces: [workspace([agent("session-1", input: 1_000)])], at: day(-1))

        ledger.record(workspaces: [workspace([agent("session-1", input: 200)])], at: now)
        #expect(ledger.dayTokens(at: now).total == 0)

        ledger.record(workspaces: [workspace([agent("session-1", input: 1_000)])], at: now)
        #expect(ledger.dayTokens(at: now).total == 0)

        ledger.record(workspaces: [workspace([agent("session-1", input: 1_500)])], at: now)
        #expect(ledger.dayTokens(at: now).total == 500)
    }

    @Test func sessionBaselineSurvivesDayHistoryPruning() {
        var ledger = DailyTokenLedger(calendar: calendar)
        ledger.record(workspaces: [workspace([agent("session-old", input: 1_000)])], at: day(-31))

        ledger.record(workspaces: [workspace([agent("session-old", input: 1_500)])], at: now)

        #expect(ledger.dayTokens(at: day(-31)).total == 0)
        #expect(ledger.dayTokens(at: now).total == 500)
    }

    @Test func sessionDroppedAndRecreatedBooksItsNewTurns() {
        var ledger = DailyTokenLedger(calendar: calendar)
        ledger.record(workspaces: [workspace([agent("session-1", input: 5_000)])], at: now)
        ledger.record(workspaces: [], at: now)
        ledger.record(workspaces: [workspace([agent("session-1", input: 800)])], at: now)

        #expect(ledger.summary(at: now).today == 5_800)
    }

    @Test func sessionResetSignalBooksNewTurnsWithoutObservedDrop() {
        var ledger = DailyTokenLedger(calendar: calendar)
        ledger.record(workspaces: [workspace([agent("session-1", input: 5_000)])], at: now)
        ledger.record(
            workspaces: [workspace([agent("session-1", input: 800, countsFromStart: false)])],
            at: now
        )

        #expect(ledger.summary(at: now).today == 5_800)
    }

    @Test func relaunchWithinTenMinutesRebasesFullReplayOverPartialBaseline() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "truesight-token-ledger-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appending(path: "token-ledger.json", directoryHint: .notDirectory)

        var firstRun = DailyTokenLedger(calendar: calendar)
        firstRun.record(
            workspaces: [workspace([agent("session-1", input: 800, countsFromStart: false)])],
            at: now
        )
        #expect(firstRun.summary(at: now).today == 800)
        try firstRun.save(to: fileURL)

        var secondRun = DailyTokenLedger.load(from: fileURL, calendar: calendar)
        secondRun.record(
            workspaces: [workspace([agent("session-1", input: 5_800, countsFromStart: true)])],
            at: now
        )
        #expect(secondRun.summary(at: now).today == 800)

        secondRun.record(
            workspaces: [workspace([agent("session-1", input: 6_000, countsFromStart: true)])],
            at: now
        )
        #expect(secondRun.summary(at: now).today == 1_000)
    }

    @Test func partialBaselineSurvivesPurgeRecreateThenRelaunchRebases() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "truesight-token-ledger-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appending(path: "token-ledger.json", directoryHint: .notDirectory)

        var firstRun = DailyTokenLedger(calendar: calendar)
        firstRun.record(
            workspaces: [workspace([agent("session-1", input: 800, countsFromStart: false)])],
            at: now
        )
        firstRun.record(workspaces: [], at: now)
        firstRun.record(
            workspaces: [workspace([agent("session-1", input: 300, countsFromStart: false)])],
            at: now
        )
        #expect(firstRun.summary(at: now).today == 1_100)
        try firstRun.save(to: fileURL)

        var secondRun = DailyTokenLedger.load(from: fileURL, calendar: calendar)
        secondRun.record(
            workspaces: [workspace([agent("session-1", input: 6_100, countsFromStart: true)])],
            at: now
        )
        #expect(secondRun.summary(at: now).today == 1_100)

        secondRun.record(
            workspaces: [workspace([agent("session-1", input: 6_200, countsFromStart: true)])],
            at: now
        )
        #expect(secondRun.summary(at: now).today == 1_200)
    }

    @Test func persistenceRoundTripDoesNotDoubleCountOnRelaunch() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "truesight-token-ledger-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appending(path: "token-ledger.json", directoryHint: .notDirectory)

        var firstRun = DailyTokenLedger(calendar: calendar)
        let initialAgent = agent("session-1", input: 2_000, output: 500, cacheHit: 1_000)
        firstRun.record(workspaces: [workspace([initialAgent])], at: now)
        try firstRun.save(to: fileURL)

        // Relaunch with the same session still in the store, plus 300 new output tokens.
        var secondRun = DailyTokenLedger.load(from: fileURL, calendar: calendar)
        secondRun.record(workspaces: [workspace([initialAgent])], at: now)
        #expect(secondRun.summary(at: now).today == 3_500)

        let grownAgent = agent("session-1", input: 2_000, output: 800, cacheHit: 1_000)
        secondRun.record(workspaces: [workspace([grownAgent])], at: now)
        #expect(secondRun.summary(at: now).today == 3_800)
    }
}
