import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

private struct AntigravityFixture {
    let root: URL
    let clock: TestClock

    init(clock: TestClock = TestClock(start: Date())) throws {
        let name = "truesight-antigravity-\(UUID().uuidString)"
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        self.root = root
        self.clock = clock
    }

    func transcriptURL(conversationID: String) -> URL {
        root.appending(path: conversationID, directoryHint: .isDirectory)
            .appending(path: ".system_generated", directoryHint: .isDirectory)
            .appending(path: "logs", directoryHint: .isDirectory)
            .appending(path: "transcript.jsonl", directoryHint: .notDirectory)
    }

    func append(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    func truncate(to text: String, at url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: Data(text.utf8))
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private func makeAntigravityTailer(
    _ fixture: AntigravityFixture,
    checkpoints: [TailerCheckpoint] = []
) -> TranscriptTailer {
    TranscriptTailer(
        sources: [.antigravity(root: fixture.root)],
        checkpoints: checkpoints,
        clock: { fixture.clock.now() }
    )
}

private func antigravityLine(
    stepIndex: Int,
    source: String = "MODEL",
    type: String = "PLANNER_RESPONSE",
    status: String = "DONE",
    createdAt: String = "2026-12-17T08:51:35Z",
    model: String? = "gemini-4-hydrogen-medium",
    inputTokens: Int = 28418,
    cacheReadTokens: Int = 0,
    outputTokens: Int = 317,
    toolCalls: [[String: Any]] = [["name": "read_file", "arguments": "{\"path\":\"/secret\"}"]]
) throws -> String {
    var payload: [String: Any] = [
        "step_index": stepIndex,
        "source": source,
        "type": type,
        "status": status,
        "created_at": createdAt,
        "input_tokens": inputTokens,
        "cache_read_tokens": cacheReadTokens,
        "output_tokens": outputTokens,
        "content": "sensitive prompt or response text",
        "thinking": "private chain of thought",
        "tool_calls": toolCalls,
    ]
    if let model {
        payload["model"] = model
    }
    let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    return String(bytes: data, encoding: .utf8) ?? ""
}

@Suite("Antigravity transcript tailing")
struct AntigravityTailerTests {
    @Test func discoversTranscriptInsideSystemGeneratedLogsAndParsesSchema() async throws {
        let fixture = try AntigravityFixture()
        defer { fixture.remove() }

        let conversationID = "08691007-0575-49d4-96ba-688d71fec697"
        let url = fixture.transcriptURL(conversationID: conversationID)
        try fixture.append(
            try antigravityLine(
                stepIndex: 1,
                model: "gemini-4-hydrogen-medium",
                inputTokens: 28_418,
                cacheReadTokens: 1_582,
                outputTokens: 317
            ) + "\n",
            to: url
        )

        // Noise at the root that should be ignored by discovery.
        let strayFile = fixture.root.appending(path: "notes.txt")
        try Data("ignore".utf8).write(to: strayFile)
        let emptyDir = fixture.root.appending(path: "no-transcript-dir", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)

        let tailer = makeAntigravityTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 2)
        let descriptor = try #require(appeared(in: events).first)
        #expect(descriptor.id == conversationID)
        #expect(descriptor.projectPath == "Antigravity")
        #expect(descriptor.provider == "google")
        #expect(descriptor.modelName == "gemini-4-hydrogen-medium")
        #expect(descriptor.parentSessionID == nil)
        #expect(descriptor.harness?.kind == .antigravity)
        #expect(descriptor.harness?.transport == .jsonl)
        #expect(descriptor.harness?.sessionID == conversationID)

        let turn = try #require(turns(in: events).first)
        #expect(turn.sessionID == conversationID)
        #expect(turn.modelName == "gemini-4-hydrogen-medium")
        #expect(turn.inputTokens == 28_418)
        #expect(turn.cacheHitTokens == 1_582)
        #expect(turn.outputTokens == 317)
        #expect(turn.currentContextTokens == 30_000)
        #expect(turn.eventID == "step-1")
        #expect(turn.occurredAt == TranscriptTimestamp.parse("2026-12-17T08:51:35Z"))

        let cost = try #require(await tailer.cost(forSession: conversationID))
        #expect(cost.providerReportedUSD == nil)
        #expect(cost.locallyEstimatedUSD != nil)
        #expect(cost.provenance == .locallyEstimated)
        await tailer.shutdown()
    }

    @Test func claudeModelInsideAntigravityAttributesProviderToAnthropic() async throws {
        let fixture = try AntigravityFixture()
        defer { fixture.remove() }

        let conversationID = "conv-claude"
        let url = fixture.transcriptURL(conversationID: conversationID)
        try fixture.append(
            try antigravityLine(
                stepIndex: 2,
                model: "claude-sonnet-4-6",
                inputTokens: 1_000,
                cacheReadTokens: 200,
                outputTokens: 150
            ) + "\n",
            to: url
        )

        let tailer = makeAntigravityTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 2)
        let descriptor = try #require(appeared(in: events).first)
        #expect(descriptor.provider == "anthropic")
        #expect(descriptor.harness?.kind == .antigravity)

        let cost = try #require(await tailer.cost(forSession: conversationID))
        #expect(cost.provider == "anthropic")
        await tailer.shutdown()
    }

    @Test func deduplicatesRepeatedStepIndex() async throws {
        let fixture = try AntigravityFixture()
        defer { fixture.remove() }

        let url = fixture.transcriptURL(conversationID: "conv-dedup")
        let line1 = try antigravityLine(stepIndex: 1, inputTokens: 100, outputTokens: 20)
        let line2 = try antigravityLine(stepIndex: 2, inputTokens: 200, outputTokens: 40)
        try fixture.append([line1, line1, line2].joined(separator: "\n") + "\n", to: url)

        let tailer = makeAntigravityTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 3)
        let recordedTurns = turns(in: events)
        #expect(recordedTurns.map(\.eventID) == ["step-1", "step-2"])
        #expect(recordedTurns.map(\.inputTokens) == [100, 200])
        await tailer.shutdown()
    }

    @Test func holdsPartialLineUntilNewlineArrives() async throws {
        let fixture = try AntigravityFixture()
        defer { fixture.remove() }

        let url = fixture.transcriptURL(conversationID: "conv-partial")
        let line = try antigravityLine(stepIndex: 3, inputTokens: 500, outputTokens: 50) + "\n"
        let split = line.index(line.startIndex, offsetBy: line.count / 2)

        try fixture.append(String(line[..<split]), to: url)
        let tailer = makeAntigravityTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        let beforeComplete = await recorder.wait(forCount: 1, timeout: .milliseconds(200))
        #expect(beforeComplete.isEmpty)

        try fixture.append(String(line[split...]), to: url)
        await tailer.refresh()

        let events = await recorder.wait(forCount: 2)
        let recordedTurns = turns(in: events)
        #expect(recordedTurns.count == 1)
        #expect(recordedTurns.first?.eventID == "step-3")
        #expect(recordedTurns.first?.inputTokens == 500)
        await tailer.shutdown()
    }

    @Test func resumesFromSavedOffsetWithoutReplayingTurns() async throws {
        let fixture = try AntigravityFixture()
        defer { fixture.remove() }

        let url = fixture.transcriptURL(conversationID: "conv-resume")
        try fixture.append(
            try antigravityLine(stepIndex: 1, inputTokens: 100, outputTokens: 10) + "\n",
            to: url
        )

        let first = makeAntigravityTailer(fixture)
        let firstRecorder = EventRecorder(first.events())
        await first.refresh()
        _ = await firstRecorder.wait(forCount: 2)
        let checkpoints = await first.checkpoints()
        await first.shutdown()

        try fixture.append(
            try antigravityLine(stepIndex: 2, inputTokens: 250, outputTokens: 25) + "\n",
            to: url
        )

        let second = makeAntigravityTailer(fixture, checkpoints: checkpoints)
        let secondRecorder = EventRecorder(second.events())
        await second.refresh()
        let resumed = await secondRecorder.wait(forCount: 2)
        let recordedTurns = turns(in: resumed)
        #expect(recordedTurns.map(\.eventID) == ["step-2"])
        #expect(recordedTurns.map(\.inputTokens) == [250])
        await second.shutdown()
    }

    @Test func truncatedFileResetsOffsetAndReadsNewContent() async throws {
        let fixture = try AntigravityFixture()
        defer { fixture.remove() }

        let url = fixture.transcriptURL(conversationID: "conv-truncate")
        let initial =
            try [
                antigravityLine(stepIndex: 1, inputTokens: 1_000, outputTokens: 100),
                antigravityLine(stepIndex: 2, inputTokens: 2_000, outputTokens: 200),
            ].joined(separator: "\n") + "\n"
        try fixture.append(initial, to: url)

        let tailer = makeAntigravityTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)

        try fixture.truncate(
            to: try antigravityLine(stepIndex: 3, inputTokens: 42, outputTokens: 7) + "\n",
            at: url
        )
        await tailer.refresh()

        let events = await recorder.wait(forCount: 5)
        let recordedTurns = turns(in: events)
        #expect(recordedTurns.last?.eventID == "step-3")
        #expect(recordedTurns.last?.inputTokens == 42)
        await tailer.shutdown()
    }

    @Test func ignoresNonModelZeroTokenAndMalformedLines() async throws {
        let fixture = try AntigravityFixture()
        defer { fixture.remove() }

        let url = fixture.transcriptURL(conversationID: "conv-filter")
        let lines =
            try [
                "not valid json",
                antigravityLine(
                    stepIndex: 1, source: "USER", type: "USER_INPUT",
                    model: "gemini-4-hydrogen-medium", inputTokens: 150, cacheReadTokens: 0, outputTokens: 20
                ),
                antigravityLine(
                    stepIndex: 2, source: "MODEL", type: "CHECKPOINT",
                    model: "", inputTokens: 100, cacheReadTokens: 0, outputTokens: 10
                ),
                antigravityLine(
                    stepIndex: 3, source: "MODEL", type: "PLANNER_RESPONSE",
                    model: "gemini-4-hydrogen-medium", inputTokens: 0, cacheReadTokens: 0, outputTokens: 0
                ),
                antigravityLine(
                    stepIndex: 4, source: "MODEL", type: "PLANNER_RESPONSE",
                    model: "gemini-4-hydrogen-medium", inputTokens: 300, cacheReadTokens: 50, outputTokens: 25
                ),
            ].joined(separator: "\n") + "\n"
        try fixture.append(lines, to: url)

        let tailer = makeAntigravityTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 2)
        let recordedTurns = turns(in: events)
        #expect(recordedTurns.count == 1)
        #expect(recordedTurns.first?.eventID == "step-4")
        #expect(recordedTurns.first?.inputTokens == 300)
        await tailer.shutdown()
    }

    @Test func awaitsUserReflectsEmptyVsNonEmptyToolCalls() async throws {
        let fixture = try AntigravityFixture()
        defer { fixture.remove() }

        let url = fixture.transcriptURL(conversationID: "conv-awaits")
        let lines =
            try [
                antigravityLine(
                    stepIndex: 1,
                    type: "PLANNER_RESPONSE",
                    status: "DONE",
                    inputTokens: 100,
                    outputTokens: 20,
                    toolCalls: [[:]]
                ),
                antigravityLine(
                    stepIndex: 2,
                    type: "PLANNER_RESPONSE",
                    status: "DONE",
                    inputTokens: 200,
                    outputTokens: 40,
                    toolCalls: []
                ),
            ].joined(separator: "\n") + "\n"
        try fixture.append(lines, to: url)

        let tailer = makeAntigravityTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 3)
        let recordedTurns = turns(in: events)
        #expect(recordedTurns.count == 2)
        #expect(recordedTurns.first?.awaitsUser == false)
        #expect(recordedTurns.last?.awaitsUser == true)
        await tailer.shutdown()
    }
}
