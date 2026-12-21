import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

func makeCodexTailer(
    _ fixture: TailerFixture,
    checkpoints: [TailerCheckpoint] = []
) -> TranscriptTailer {
    TranscriptTailer(
        sources: [.codex(root: fixture.codexRoot)],
        checkpoints: checkpoints,
        clock: { fixture.clock.now() }
    )
}

enum CodexFixtures {
    static let firstTimestamp = "2026-11-18T10:00:00.000Z"
    static let secondTimestamp = "2026-11-18T10:00:05.000Z"
    static let thirdTimestamp = "2026-11-18T10:00:10.000Z"

    static func sessionMeta(
        id: String = "0196a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b",
        cwd: String = "/Users/dev/workspace",
        cliVersion: String = "0.24.0",
        originator: String? = nil,
        timestamp: String = firstTimestamp
    ) throws -> String {
        var payload: [String: Any] = [
            "id": id,
            "cwd": cwd,
            "cli_version": cliVersion,
        ]
        if let originator {
            payload["originator"] = originator
        }
        let record: [String: Any] = [
            "timestamp": timestamp,
            "type": "session_meta",
            "payload": payload,
        ]
        return try encode(record)
    }

    static func turnContext(
        model: String = "gpt-5-codex",
        timestamp: String = firstTimestamp
    ) throws -> String {
        let record: [String: Any] = [
            "timestamp": timestamp,
            "type": "turn_context",
            "payload": [
                "model": model
            ],
        ]
        return try encode(record)
    }

    static func tokenCount(
        last: [String: Int]? = nil,
        total: [String: Int]? = nil,
        modelContextWindow: Int? = 400_000,
        timestamp: String = firstTimestamp
    ) throws -> String {
        var info: [String: Any] = [:]
        if let last {
            info["last_token_usage"] = last
        }
        if let total {
            info["total_token_usage"] = total
        }
        if let modelContextWindow {
            info["model_context_window"] = modelContextWindow
        }
        let record: [String: Any] = [
            "timestamp": timestamp,
            "type": "event_msg",
            "payload": [
                "type": "token_count",
                "info": info,
            ],
        ]
        return try encode(record)
    }

    static func tokenCountNullInfo(timestamp: String = firstTimestamp) throws -> String {
        let record: [String: Any] = [
            "timestamp": timestamp,
            "type": "event_msg",
            "payload": [
                "type": "token_count",
                "info": NSNull(),
            ],
        ]
        return try encode(record)
    }

    static func taskComplete(timestamp: String = firstTimestamp) throws -> String {
        let record: [String: Any] = [
            "timestamp": timestamp,
            "type": "event_msg",
            "payload": [
                "type": "task_complete",
                "turn_id": "turn-1",
            ],
        ]
        return try encode(record)
    }

    static func turnAborted(
        reason: String = "interrupted",
        timestamp: String = firstTimestamp
    ) throws -> String {
        let record: [String: Any] = [
            "timestamp": timestamp,
            "type": "event_msg",
            "payload": [
                "type": "turn_aborted",
                "reason": reason,
            ],
        ]
        return try encode(record)
    }

    static func userMessage(text: String, timestamp: String = firstTimestamp) throws -> String {
        let record: [String: Any] = [
            "timestamp": timestamp,
            "type": "event_msg",
            "payload": [
                "type": "user_message",
                "message": text,
            ],
        ]
        return try encode(record)
    }

    static func usage(
        input: Int,
        cached: Int = 0,
        output: Int,
        reasoning: Int = 0
    ) -> [String: Int] {
        [
            "input_tokens": input,
            "cached_input_tokens": cached,
            "output_tokens": output,
            "reasoning_output_tokens": reasoning,
        ]
    }

    static func encode(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}

let codexSessionID = "0196a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b"

@Test func codexSessionMetaTurnContextAndTokenCountMapCorrectly() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexSessionURL(session: codexSessionID)
    let lines = try [
        CodexFixtures.sessionMeta(id: codexSessionID, cwd: "/Users/dev/codex-repo", cliVersion: "0.24.0"),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
        CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 1_000, cached: 400, output: 200, reasoning: 50),
            total: CodexFixtures.usage(input: 1_000, cached: 400, output: 200, reasoning: 50),
            modelContextWindow: 272_000
        ),
    ].joined(separator: "\n")
    try fixture.append(lines + "\n", to: url)

    let tailer = makeCodexTailer(fixture)
    let recorder = EventRecorder(tailer.events())
    await tailer.refresh()

    let events = await recorder.wait(forCount: 2)
    let descriptor = try #require(appeared(in: events).first)
    #expect(descriptor.id == codexSessionID)
    #expect(descriptor.provider == "openai")
    #expect(descriptor.modelName == "gpt-5-codex")
    #expect(descriptor.projectPath == "/Users/dev/codex-repo")
    #expect(descriptor.maxContextWindow == 272_000)
    #expect(descriptor.occurredAt == TranscriptFixtures.firstTimestamp)
    #expect(descriptor.harness?.kind == .codex)
    #expect(descriptor.harness?.version == "0.24.0")
    #expect(descriptor.harness?.transport == .jsonl)

    let turn = try #require(turns(in: events).first)
    #expect(turn.modelName == "gpt-5-codex")
    #expect(turn.inputTokens == 600)
    #expect(turn.outputTokens == 200)
    #expect(turn.cacheHitTokens == 400)
    #expect(turn.currentContextTokens == 1_000)
    #expect(turn.occurredAt == TranscriptFixtures.firstTimestamp)

    let cost = try #require(await tailer.cost(forSession: codexSessionID))
    // 600 x $1.25/M + 200 x $10.00/M + 400 x $0.125/M = 0.00075 + 0.002 + 0.00005 = 0.0028
    let estimated = try #require(cost.locallyEstimatedUSD)
    #expect(abs(estimated - 0.0028) < 0.000_000_1)
    #expect(cost.provenance == .locallyEstimated)
    #expect(cost.unavailableTurnCount == 0)
    await tailer.shutdown()
}

@Test func codexPropagatesMidSessionContextWindowChangesOnTurns() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexSessionURL(session: codexSessionID)
    let lines = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
        CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 100, output: 20),
            modelContextWindow: 272_000
        ),
        CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 200, output: 40),
            modelContextWindow: 300_000,
            timestamp: CodexFixtures.secondTimestamp
        ),
    ].joined(separator: "\n")
    try fixture.append(lines + "\n", to: url)

    let tailer = makeCodexTailer(fixture)
    let recorder = EventRecorder(tailer.events())
    await tailer.refresh()

    let events = await recorder.wait(forCount: 3)
    let turns = turns(in: events)
    #expect(turns.map(\.maxContextWindow) == [272_000, 300_000])
    await tailer.shutdown()
}

@Test func codexResumeDiffsFirstTotalOnlyTokenCountAgainstPreOffsetBaseline() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexSessionURL(session: codexSessionID)
    let opening = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
        CodexFixtures.tokenCount(
            total: CodexFixtures.usage(input: 10_000, cached: 2_000, output: 1_000, reasoning: 100)
        ),
    ].joined(separator: "\n")
    try fixture.append(opening + "\n", to: url)

    let first = makeCodexTailer(fixture)
    let firstRecorder = EventRecorder(first.events())
    await first.refresh()
    let initial = await firstRecorder.wait(forCount: 2)
    #expect(turns(in: initial).count == 1)
    let checkpoints = await first.checkpoints()
    await first.shutdown()

    let appended = try [
        CodexFixtures.turnContext(model: "gpt-5-codex", timestamp: CodexFixtures.secondTimestamp),
        CodexFixtures.tokenCount(
            total: CodexFixtures.usage(input: 10_500, cached: 2_100, output: 1_050, reasoning: 120),
            timestamp: CodexFixtures.secondTimestamp
        ),
    ].joined(separator: "\n")
    try fixture.append(appended + "\n", to: url)

    let second = makeCodexTailer(fixture, checkpoints: checkpoints)
    let secondRecorder = EventRecorder(second.events())
    await second.refresh()
    let resumed = await secondRecorder.wait(forCount: 2)
    let resumedTurns = turns(in: resumed)
    #expect(resumedTurns.count == 1)
    #expect(resumedTurns.first?.inputTokens == 400)
    #expect(resumedTurns.first?.cacheHitTokens == 100)
    #expect(resumedTurns.first?.outputTokens == 50)
    #expect(resumedTurns.first?.currentContextTokens == 500)

    try appendCodexTokenCount(
        fixture, to: url, usage: CodexFixtures.usage(input: 10_700, cached: 2_150, output: 1_100, reasoning: 130))
    await second.refresh()
    let later = await secondRecorder.wait(forCount: 3)
    let laterTurns = turns(in: later)
    #expect(laterTurns.count == 2)
    #expect(laterTurns.last?.inputTokens == 150)
    #expect(laterTurns.last?.cacheHitTokens == 50)
    #expect(laterTurns.last?.outputTokens == 50)
    await second.shutdown()
}

func appendCodexTokenCount(_ fixture: TailerFixture, to url: URL, usage: [String: Int]) throws {
    let line = try CodexFixtures.tokenCount(total: usage, timestamp: CodexFixtures.thirdTimestamp)
    try fixture.append(line + "\n", to: url)
}

@Test func codexResumeSeedsModelAndContextWithoutFreshTurnContext() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexSessionURL(session: codexSessionID)
    let opening = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
        CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 1_000, cached: 400, output: 200),
            total: CodexFixtures.usage(input: 1_000, cached: 400, output: 200)
        ),
    ].joined(separator: "\n")
    try fixture.append(opening + "\n", to: url)

    let first = makeCodexTailer(fixture)
    let firstRecorder = EventRecorder(first.events())
    await first.refresh()
    _ = await firstRecorder.wait(forCount: 2)
    let checkpoints = await first.checkpoints()
    await first.shutdown()

    let appended = try [
        CodexFixtures.tokenCount(
            total: CodexFixtures.usage(input: 1_500, cached: 500, output: 250),
            timestamp: CodexFixtures.secondTimestamp
        ),
        CodexFixtures.taskComplete(timestamp: CodexFixtures.thirdTimestamp),
    ].joined(separator: "\n")
    try fixture.append(appended + "\n", to: url)

    let second = makeCodexTailer(fixture, checkpoints: checkpoints)
    let secondRecorder = EventRecorder(second.events())
    await second.refresh()

    let events = await secondRecorder.wait(forCount: 3)
    let recorded = turns(in: events)
    #expect(recorded.count == 2)
    #expect(recorded.first?.modelName == "gpt-5-codex")
    #expect(recorded.first?.inputTokens == 400)
    #expect(recorded.first?.cacheHitTokens == 100)
    #expect(recorded.first?.outputTokens == 50)
    #expect(recorded.first?.currentContextTokens == 500)
    #expect(recorded.last?.awaitsUser == false)
    #expect(recorded.last?.modelName == "gpt-5-codex")
    #expect(recorded.last?.currentContextTokens == 500)
    await second.shutdown()
}

@Test func codexResumeSeedsContextForImmediateTaskComplete() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexSessionURL(session: codexSessionID)
    let opening = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
        CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 1_000, cached: 400, output: 200),
            total: CodexFixtures.usage(input: 1_000, cached: 400, output: 200)
        ),
    ].joined(separator: "\n")
    try fixture.append(opening + "\n", to: url)

    let first = makeCodexTailer(fixture)
    let firstRecorder = EventRecorder(first.events())
    await first.refresh()
    _ = await firstRecorder.wait(forCount: 2)
    let checkpoints = await first.checkpoints()
    await first.shutdown()

    try fixture.append(
        try CodexFixtures.taskComplete(timestamp: CodexFixtures.secondTimestamp) + "\n",
        to: url
    )

    let second = makeCodexTailer(fixture, checkpoints: checkpoints)
    let secondRecorder = EventRecorder(second.events())
    await second.refresh()

    let events = await secondRecorder.wait(forCount: 2)
    let recorded = turns(in: events)
    #expect(recorded.count == 1)
    #expect(recorded.first?.awaitsUser == false)
    #expect(recorded.first?.modelName == "gpt-5-codex")
    #expect(recorded.first?.currentContextTokens == 1_000)
    await second.shutdown()
}
