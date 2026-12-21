import Foundation
import Testing
import TrueSightCore

struct TokenLedgerReplayTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    private var now: Date { calendar.startOfDay(for: TrueSightFixtures.referenceDate).addingTimeInterval(12 * 3600) }

    private func agent(
        _ id: String,
        input: Int,
        countsFromStart: Bool,
        isReplaying: Bool = false
    ) -> AgentNode {
        AgentNode(
            id: id,
            provider: "anthropic",
            modelName: "claude-sonnet",
            status: .working,
            inputTokens: input,
            lastTokenAt: now,
            countsFromStart: countsFromStart,
            isReplaying: isReplaying
        )
    }

    private func workspace(_ agent: AgentNode) -> WorkspaceSession {
        WorkspaceSession(projectPath: "/Users/dev/code/true-sight", orchestrator: agent)
    }

    @Test func incrementalReplayOverPartialBaselineDoesNotBookReplayHistory() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "truesight-token-ledger-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appending(path: "token-ledger.json", directoryHint: .notDirectory)

        var firstRun = DailyTokenLedger(calendar: calendar)
        firstRun.record(
            workspaces: [workspace(agent("session-1", input: 500, countsFromStart: false))],
            at: now
        )
        try firstRun.save(to: fileURL)

        var secondRun = DailyTokenLedger.load(from: fileURL, calendar: calendar)
        secondRun.record(
            workspaces: [workspace(agent("session-1", input: 0, countsFromStart: true, isReplaying: true))],
            at: now
        )
        #expect(secondRun.summary(at: now).today == 500)

        secondRun.record(
            workspaces: [workspace(agent("session-1", input: 1_200, countsFromStart: true, isReplaying: true))],
            at: now
        )
        #expect(secondRun.summary(at: now).today == 500)

        secondRun.record(
            workspaces: [workspace(agent("session-1", input: 5_500, countsFromStart: true, isReplaying: false))],
            at: now
        )
        #expect(secondRun.summary(at: now).today == 500)

        secondRun.record(
            workspaces: [workspace(agent("session-1", input: 5_700, countsFromStart: true, isReplaying: false))],
            at: now
        )
        #expect(secondRun.summary(at: now).today == 700)
    }
}
