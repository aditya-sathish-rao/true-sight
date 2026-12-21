import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

@Suite("Native session identity and run outcomes")
struct AgentIdentityAndOutcomeTests {
    @Test func codexDesktopSessionCarriesItsThreadIdAndSuccessOutcome() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let threadID = "0196a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b"
        let url = fixture.codexSessionURL(session: "codex-desktop")
        let lines = try [
            CodexFixtures.sessionMeta(id: threadID, originator: "Codex Desktop"),
            CodexFixtures.turnContext(model: "gpt-5-codex"),
            CodexFixtures.tokenCount(
                last: CodexFixtures.usage(input: 100, output: 20),
                total: CodexFixtures.usage(input: 100, output: 20)
            ),
            CodexFixtures.taskComplete(timestamp: CodexFixtures.secondTimestamp),
        ]
        try fixture.append(lines.joined(separator: "\n") + "\n", to: url)

        let tailer = makeCodexTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 4)
        guard case .sessionAppeared(let descriptor)? = events.first else {
            Issue.record("expected session appearance")
            return
        }
        #expect(
            descriptor.nativeSession
                == NativeSessionReference(host: .codexDesktop, kind: .id, value: threadID)
        )
        #expect(
            events.contains {
                if case .runOutcome(let outcome) = $0 {
                    outcome.kind == .succeeded && outcome.sessionID == "codex-desktop"
                } else {
                    false
                }
            }
        )
        await tailer.shutdown()
    }

    @Test func codexTurnAbortedMapsInterruptToCancelledAndOtherReasonsToFailed() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.codexSessionURL(session: "codex-aborted")
        let lines = try [
            CodexFixtures.sessionMeta(),
            CodexFixtures.turnContext(model: "gpt-5-codex"),
            CodexFixtures.tokenCount(
                last: CodexFixtures.usage(input: 100, output: 20),
                total: CodexFixtures.usage(input: 100, output: 20)
            ),
            CodexFixtures.turnAborted(
                reason: "interrupted",
                timestamp: CodexFixtures.secondTimestamp
            ),
            CodexFixtures.turnAborted(
                reason: "provider_error",
                timestamp: CodexFixtures.thirdTimestamp
            ),
        ]
        try fixture.append(lines.joined(separator: "\n") + "\n", to: url)

        let tailer = makeCodexTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 4)
        let outcomes = events.compactMap { event -> RunOutcome? in
            if case .runOutcome(let outcome) = event { return outcome }
            return nil
        }
        #expect(outcomes.map(\.kind) == [.cancelled, .failed])
        await tailer.shutdown()
    }

    @Test func piStopReasonDistinguishesFailureFromCancellation() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.piSessionURL(session: "pi-outcomes")
        let lines = try [
            PiSessionFixtures.header(),
            PiSessionFixtures.turn(
                PiTurnFixture(input: 10, output: 2, stopReason: "error")
            ),
            PiSessionFixtures.turn(
                PiTurnFixture(
                    input: 20,
                    output: 4,
                    timestamp: PiSessionFixtures.secondTimestamp,
                    stopReason: "aborted"
                )
            ),
        ].joined(separator: "\n")
        try fixture.append(lines + "\n", to: url)

        let tailer = makePiTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()

        let events = await recorder.wait(forCount: 5)
        let outcomes = events.compactMap { event -> RunOutcome? in
            if case .runOutcome(let outcome) = event { return outcome }
            return nil
        }
        #expect(outcomes.map(\.kind) == [.failed, .cancelled])
        await tailer.shutdown()
    }
}
