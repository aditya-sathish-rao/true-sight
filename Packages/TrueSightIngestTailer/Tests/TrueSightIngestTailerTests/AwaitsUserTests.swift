import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

@Suite("Awaits user signals")
struct AwaitsUserTests {
    @Test func piAwaitsUserReflectsStopReason() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.piSessionURL(session: piSession)
        let lines = try [
            PiSessionFixtures.header(),
            PiSessionFixtures.turn(
                PiTurnFixture(input: 10, output: 2, stopReason: "toolUse")
            ),
            PiSessionFixtures.turn(
                PiTurnFixture(
                    input: 20,
                    output: 4,
                    timestamp: PiSessionFixtures.secondTimestamp,
                    stopReason: "stop"
                )
            ),
        ].joined(separator: "\n")
        try fixture.append(lines + "\n", to: url)

        let tailer = makePiTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 3)
        let turnEvents = turns(in: events)
        #expect(turnEvents.count == 2)
        #expect(turnEvents.first?.awaitsUser == false)
        #expect(turnEvents.last?.awaitsUser == true)
        await tailer.shutdown()
    }

    @Test func claudeCodeSubagentTranscriptMarksItsOwnTurnEnd() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let parent = "parent-session"
        let parentTurn = try TranscriptFixtures.turn(
            TurnFixture(session: parent, input: 10, output: 2, stopReason: "end_turn")
        )
        let subagentTurn = try TranscriptFixtures.turn(
            TurnFixture(
                session: parent,
                input: 4,
                output: 1,
                timestamp: "2026-11-18T10:00:05.000Z",
                stopReason: "end_turn"
            )
        )
        try fixture.append(parentTurn + "\n", to: fixture.sessionURL(session: parent))
        try fixture.append(
            subagentTurn + "\n",
            to: fixture.subagentURL(agent: "child", parent: parent)
        )

        let tailer = TranscriptTailer(
            sources: [.claudeCode(root: fixture.root)],
            clock: { fixture.clock.now() }
        )
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 4)
        let turns = turns(in: events)
        #expect(turns.first { $0.sessionID == parent }?.awaitsUser == true)
        #expect(turns.first { $0.sessionID == "agent-child" }?.awaitsUser == true)
        await tailer.shutdown()
    }

    @Test func claudeCodeSidechainRecordNeverAwaitsUser() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.sessionURL(session: "session-1")
        let parentTurn = try TranscriptFixtures.turn(
            TurnFixture(input: 10, output: 2, uuid: "turn-1", stopReason: "tool_use")
        )
        let sidechainTurn = try TranscriptFixtures.turn(
            TurnFixture(
                input: 20,
                output: 4,
                timestamp: "2026-11-18T10:00:05.000Z",
                uuid: "turn-2",
                parentUuid: "turn-1",
                isSidechain: true,
                stopReason: "end_turn"
            )
        )
        try fixture.append(parentTurn + "\n" + sidechainTurn + "\n", to: url)

        let tailer = TranscriptTailer(
            sources: [.claudeCode(root: fixture.root)],
            clock: { fixture.clock.now() }
        )
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 3)
        let turns = turns(in: events)
        #expect(turns.count == 2)
        #expect(turns.allSatisfy { $0.awaitsUser == false })
        await tailer.shutdown()
    }

    @Test func codexTaskCompleteEmitsAwaitsUserTurnWithoutDecodingContent() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.codexSessionURL(session: "codex-task-complete")
        let lines = try [
            codexSessionMetaLine(),
            codexTurnContextLine(),
            codexTokenCountLine(),
            codexTaskCompleteLine(),
        ]
        try fixture.append(lines.joined(separator: "\n") + "\n", to: url)

        let tailer = TranscriptTailer(
            sources: [.codex(root: fixture.codexRoot)],
            clock: { fixture.clock.now() }
        )
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 4)
        let turnEvents = turns(in: events)
        #expect(turnEvents.count == 2)
        #expect(turnEvents.first?.awaitsUser == false)
        #expect(turnEvents.last?.awaitsUser == false)
        #expect(
            events.contains {
                if case .runOutcome(let outcome) = $0 {
                    outcome.kind == .succeeded && outcome.sessionID == "codex-task-complete"
                } else {
                    false
                }
            }
        )
        #expect(turnEvents.last?.inputTokens == 0)
        #expect(turnEvents.last?.outputTokens == 0)
        #expect(turnEvents.last?.cacheHitTokens == 0)
        #expect(turnEvents.last?.currentContextTokens == 100)
        #expect(turnEvents.last?.modelName == "gpt-5-codex")
        #expect(String(describing: events).contains("SECRET_CODEX_RESPONSE_TEXT") == false)
        #expect(await tailer.cost(forSession: "codex-task-complete")?.unavailableTurnCount == 0)
        await tailer.shutdown()
    }
}

private func codexLine(_ record: [String: Any]) throws -> String {
    let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
    return String(bytes: data, encoding: .utf8) ?? ""
}

private func codexSessionMetaLine() throws -> String {
    try codexLine([
        "timestamp": "2026-11-18T10:00:00.000Z",
        "type": "session_meta",
        "payload": [
            "id": "0196a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b",
            "cwd": "/Users/dev/workspace",
            "cli_version": "0.24.0",
        ],
    ])
}

private func codexTurnContextLine() throws -> String {
    try codexLine([
        "timestamp": "2026-11-18T10:00:00.000Z",
        "type": "turn_context",
        "payload": ["model": "gpt-5-codex"],
    ])
}

private func codexTokenCountLine() throws -> String {
    try codexLine([
        "timestamp": "2026-11-18T10:00:00.000Z",
        "type": "event_msg",
        "payload": [
            "type": "token_count",
            "info": [
                "last_token_usage": [
                    "input_tokens": 100,
                    "cached_input_tokens": 50,
                    "output_tokens": 20,
                    "reasoning_output_tokens": 0,
                ]
            ],
        ],
    ])
}

private func codexTaskCompleteLine() throws -> String {
    try codexLine([
        "timestamp": "2026-11-18T10:00:05.000Z",
        "type": "event_msg",
        "payload": [
            "type": "task_complete",
            "turn_id": "turn-1",
            "last_agent_message": "SECRET_CODEX_RESPONSE_TEXT",
        ],
    ])
}
