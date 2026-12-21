import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

@Test func piMidSessionProviderSwitchEmitsNewProviderOnTurnAppended() async throws {
    let fixture = try TailerFixture()
    defer { fixture.remove() }
    let url = fixture.piSessionURL(session: piSession)
    let lines = try [
        PiSessionFixtures.header(),
        PiSessionFixtures.turn(
            PiTurnFixture(
                model: "meta/muse-ember-1.1:free",
                provider: "openrouter",
                input: 100,
                output: 20,
                timestamp: "2026-11-18T10:00:00.000Z"
            )
        ),
        PiSessionFixtures.turn(
            PiTurnFixture(
                model: "deepseek-flash",
                provider: "deepseek",
                input: 200,
                output: 40,
                timestamp: PiSessionFixtures.secondTimestamp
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
    #expect(turnEvents.first?.provider == "openrouter")
    #expect(turnEvents.first?.modelName == "meta/muse-ember-1.1:free")
    #expect(turnEvents.last?.provider == "deepseek")
    #expect(turnEvents.last?.modelName == "deepseek-flash")
    await tailer.shutdown()
}
