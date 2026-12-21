import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

@Test func codexDeduplicatesRepeatedTotalTokenUsageSnapshots() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexSessionURL(session: codexSessionID)
    let firstTotal = CodexFixtures.usage(input: 500, cached: 100, output: 80, reasoning: 20)
    let firstLast = CodexFixtures.usage(input: 500, cached: 100, output: 80, reasoning: 20)
    let secondTotal = CodexFixtures.usage(input: 800, cached: 300, output: 140, reasoning: 35)
    let secondLast = CodexFixtures.usage(input: 300, cached: 200, output: 60, reasoning: 15)

    let lines = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.tokenCountNullInfo(),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
        CodexFixtures.tokenCount(last: firstLast, total: firstTotal),
        // Duplicate snapshot emitted immediately after: must not be double-counted.
        CodexFixtures.tokenCount(last: firstLast, total: firstTotal),
        CodexFixtures.tokenCount(
            last: secondLast,
            total: secondTotal,
            timestamp: CodexFixtures.secondTimestamp
        ),
    ].joined(separator: "\n")
    try fixture.append(lines + "\n", to: url)

    let tailer = makeCodexTailer(fixture)
    let recorder = EventRecorder(tailer.events())
    await tailer.refresh()

    let events = await recorder.wait(forCount: 3)
    let recorded = turns(in: events)
    #expect(recorded.count == 2)
    #expect(recorded.map(\.inputTokens) == [400, 100])
    #expect(recorded.map(\.cacheHitTokens) == [100, 200])
    #expect(recorded.map(\.outputTokens) == [80, 60])
    await tailer.shutdown()
}

@Test func codexFallsBackToTotalTokenUsageDeltaWhenLastIsAbsent() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexSessionURL(session: codexSessionID)
    let lines = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.turnContext(model: "unpriced-codex-model"),
        CodexFixtures.tokenCount(
            total: CodexFixtures.usage(input: 100, cached: 50, output: 25, reasoning: 10)
        ),
        CodexFixtures.tokenCount(
            total: CodexFixtures.usage(input: 250, cached: 150, output: 75, reasoning: 30),
            timestamp: CodexFixtures.secondTimestamp
        ),
    ].joined(separator: "\n")
    try fixture.append(lines + "\n", to: url)

    let tailer = makeCodexTailer(fixture)
    let recorder = EventRecorder(tailer.events())
    await tailer.refresh()

    let events = await recorder.wait(forCount: 3)
    let recorded = turns(in: events)
    #expect(recorded.map(\.inputTokens) == [50, 50])
    #expect(recorded.map(\.cacheHitTokens) == [50, 100])
    #expect(recorded.map(\.outputTokens) == [25, 50])
    #expect(recorded.map(\.currentContextTokens) == [100, 150])

    let cost = try #require(await tailer.cost(forSession: codexSessionID))
    #expect(cost.locallyEstimatedUSD == nil)
    #expect(cost.unavailableTurnCount == 2)
    #expect(cost.provenance == .unavailable)
    await tailer.shutdown()
}

@Test func codexLineSplitAcrossTwoWritesIsHeldUntilComplete() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexSessionURL(session: codexSessionID)
    let header = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
    ].joined(separator: "\n")
    try fixture.append(header + "\n", to: url)

    let turnLine =
        try CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 40, cached: 20, output: 10, reasoning: 5)
        ) + "\n"
    let splitIndex = turnLine.index(turnLine.startIndex, offsetBy: turnLine.count / 2)
    try fixture.append(String(turnLine[..<splitIndex]), to: url)

    let tailer = makeCodexTailer(fixture)
    let recorder = EventRecorder(tailer.events())
    await tailer.refresh()
    let whileIncomplete = await recorder.wait(forCount: 1, timeout: .milliseconds(200))
    #expect(whileIncomplete.isEmpty)

    try fixture.append(String(turnLine[splitIndex...]), to: url)
    await tailer.refresh()

    let events = await recorder.wait(forCount: 2)
    let recorded = turns(in: events)
    #expect(recorded.count == 1)
    #expect(recorded.first?.inputTokens == 20)
    #expect(recorded.first?.cacheHitTokens == 20)
    #expect(recorded.first?.outputTokens == 10)
    await tailer.shutdown()
}

@Test func codexResumesFromSavedOffsetWithNoDuplicateTurns() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexSessionURL(session: codexSessionID)
    let opening = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
        CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 10, output: 2),
            total: CodexFixtures.usage(input: 10, output: 2)
        ),
        CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 20, output: 4),
            total: CodexFixtures.usage(input: 30, output: 6),
            timestamp: CodexFixtures.secondTimestamp
        ),
    ].joined(separator: "\n")
    try fixture.append(opening + "\n", to: url)

    let first = makeCodexTailer(fixture)
    let firstRecorder = EventRecorder(first.events())
    await first.refresh()
    let initial = await firstRecorder.wait(forCount: 3)
    #expect(appeared(in: initial).map(\.id) == [codexSessionID])
    #expect(turns(in: initial).map(\.inputTokens) == [10, 20])
    let checkpoints = await first.checkpoints()
    await first.shutdown()

    let appended = try [
        CodexFixtures.turnContext(model: "gpt-5-codex", timestamp: CodexFixtures.thirdTimestamp),
        CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 30, output: 6),
            total: CodexFixtures.usage(input: 60, output: 12),
            timestamp: CodexFixtures.thirdTimestamp
        ),
    ].joined(separator: "\n")
    try fixture.append(appended + "\n", to: url)

    let second = makeCodexTailer(fixture, checkpoints: checkpoints)
    let secondRecorder = EventRecorder(second.events())
    await second.refresh()
    let resumed = await secondRecorder.wait(forCount: 2)
    #expect(turns(in: resumed).map(\.inputTokens) == [30])
    await second.shutdown()
}

@Test func codexTruncatedFileResetsOffsetAndReadsNewContent() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexSessionURL(session: codexSessionID)
    let initial = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
        CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 10, output: 2),
            total: CodexFixtures.usage(input: 10, output: 2)
        ),
        CodexFixtures.tokenCount(
            last: CodexFixtures.usage(input: 20, output: 4),
            total: CodexFixtures.usage(input: 30, output: 6),
            timestamp: CodexFixtures.secondTimestamp
        ),
    ].joined(separator: "\n")
    try fixture.append(initial + "\n", to: url)

    let tailer = makeCodexTailer(fixture)
    let recorder = EventRecorder(tailer.events())
    await tailer.refresh()
    let firstEvents = await recorder.wait(forCount: 3)
    #expect(turns(in: firstEvents).map(\.inputTokens) == [10, 20])

    let replacement = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
        // Smaller cumulative total without last_token_usage proves reader state was reset.
        CodexFixtures.tokenCount(
            total: CodexFixtures.usage(input: 15, output: 3)
        ),
    ].joined(separator: "\n")
    try fixture.truncate(to: replacement + "\n", at: url)
    await tailer.refresh()

    let events = await recorder.wait(forCount: 5)
    #expect(turns(in: events).map(\.inputTokens) == [10, 20, 15])
    #expect(turns(in: events).last?.outputTokens == 3)
    await tailer.shutdown()
}

@Test func codexTranscriptContentCanNotReachATurnRecord() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.codexRoot.appending(path: "custom-codex-session.jsonl")
    let secret = "SECRET_CODEX_PROMPT_TEXT"
    let lines = try [
        CodexFixtures.sessionMeta(),
        CodexFixtures.userMessage(text: secret),
        CodexFixtures.turnContext(model: "gpt-5-codex"),
        CodexFixtures.tokenCount(last: CodexFixtures.usage(input: 15, output: 3)),
    ].joined(separator: "\n")
    try fixture.append(lines + "\n", to: url)

    let tailer = makeCodexTailer(fixture)
    let recorder = EventRecorder(tailer.events())
    await tailer.refresh()

    let events = await recorder.wait(forCount: 2)
    #expect(appeared(in: events).first?.id == "custom-codex-session")
    #expect(turns(in: events).count == 1)
    #expect(String(describing: events).contains(secret) == false)
    await tailer.shutdown()
}
