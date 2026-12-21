import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

@Test func sessionReappearingAfterEndMarksCountersAsRestarted() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.sessionURL(session: "session-1")
    let firstTurn = try TranscriptFixtures.turn(TurnFixture(input: 10, output: 2))
    try fixture.append(firstTurn + "\n", to: url)

    let tailer = makeTailer(fixture)
    let recorder = EventRecorder(tailer.events())
    await tailer.refresh()
    _ = await recorder.wait(forCount: 2)

    fixture.clock.advance(by: TailerDefaults.sessionEndedIdleSeconds + 1)
    await tailer.refresh()
    let endedEvents = await recorder.wait(forCount: 3)
    #expect(ended(in: endedEvents) == ["session-1"])

    let secondTurn = try TranscriptFixtures.turn(
        TurnFixture(input: 5, output: 1, timestamp: "2026-11-18T10:00:05.000Z")
    )
    try fixture.append(secondTurn + "\n", to: url)
    await tailer.refresh()

    let events = await recorder.wait(forCount: 5)
    let descriptors = appeared(in: events)
    #expect(descriptors.count == 2)
    #expect(descriptors.first?.countsFromStart == true)
    #expect(descriptors.last?.countsFromStart == false)
    await tailer.shutdown()
}

@Test func claudeCodeAwaitsUserReflectsStopReason() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.sessionURL(session: "session-1")
    let toolUseTurn = try TranscriptFixtures.turn(
        TurnFixture(input: 10, output: 2, stopReason: "tool_use")
    )
    let endTurn = try TranscriptFixtures.turn(
        TurnFixture(
            input: 20,
            output: 4,
            timestamp: "2026-11-18T10:00:05.000Z",
            stopReason: "end_turn"
        )
    )
    try fixture.append(toolUseTurn + "\n" + endTurn + "\n", to: url)

    let tailer = makeTailer(fixture)
    let recorder = EventRecorder(tailer.events())
    await tailer.refresh()

    let events = await recorder.wait(forCount: 3)
    let turnEvents = turns(in: events)
    #expect(turnEvents.count == 2)
    #expect(turnEvents.first?.awaitsUser == false)
    #expect(turnEvents.last?.awaitsUser == true)
    await tailer.shutdown()
}

@Test func initialReplayMarksAppearanceAndLastTurnThenLaterTurnsAreIncremental() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.sessionURL(session: "session-1")
    let first = try TranscriptFixtures.turn(TurnFixture(input: 10, output: 2))
    let second = try TranscriptFixtures.turn(
        TurnFixture(input: 20, output: 4, timestamp: "2026-11-18T10:00:05.000Z")
    )
    try fixture.append(first + "\n" + second + "\n", to: url)

    let tailer = makeTailer(fixture)
    let recorder = EventRecorder(tailer.events())
    await tailer.refresh()

    let initial = await recorder.wait(forCount: 3)
    #expect(appeared(in: initial).count == 1)
    #expect(appeared(in: initial).first?.isReplay == true)
    #expect(turns(in: initial).map(\.endsReplay) == [false, true])

    let third = try TranscriptFixtures.turn(
        TurnFixture(input: 30, output: 6, timestamp: "2026-11-18T10:00:10.000Z")
    )
    try fixture.append(third + "\n", to: url)
    await tailer.refresh()

    let all = await recorder.wait(forCount: 4)
    #expect(appeared(in: all).count == 1)
    #expect(turns(in: all).map(\.endsReplay) == [false, true, false])
    await tailer.shutdown()
}
