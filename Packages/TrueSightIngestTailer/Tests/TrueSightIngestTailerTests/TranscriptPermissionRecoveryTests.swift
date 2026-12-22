import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

@Suite("Transcript permission recovery")
struct TranscriptPermissionRecoveryTests {
    @Test func reorderedPartialRepliesStillResumeWorking() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        let tailer = makeOpenCodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        try fixture.append(
            try openCodeLine("e1", type: "working", seconds: 0, model: "example-model") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)

        try fixture.append(
            try openCodeLine("e2", type: "permission.asked", seconds: 1, requestID: "p1") + "\n"
                + openCodeLine("e3", type: "permission.asked", seconds: 10, requestID: "p2") + "\n",
            to: url
        )
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)

        try fixture.append(
            try openCodeLine("e4", type: "permission.replied", seconds: 11, requestID: "p2") + "\n"
                + openCodeLine("e5", type: "permission.replied", seconds: 10.5, requestID: "p1") + "\n",
            to: url
        )
        await tailer.refresh()
        let events = await recorder.wait(forCount: 4)
        #expect(statusActivities(in: events).last == .working)
        let replies = await tailer.checkpoints().first?.pendingPermissionDates ?? [:]
        #expect(replies.isEmpty)
        await tailer.shutdown()
    }

    @Test func checkpointResumeSeedsRecoveredMetadataWhenFirstOrLastLineIsMalformed() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        let malformedFirst = try openCodeLine(
            "bad-first", type: "working", seconds: 0, workspace: "/bad-first", model: "bad-first"
        ).replacingOccurrences(of: "2026-12-21T09:00:00.000Z", with: "not-a-timestamp")
        let malformedLast = try openCodeLine(
            "bad-last", type: "working", seconds: 4, workspace: "/bad-last", model: "bad-last"
        ).replacingOccurrences(of: "2026-12-21T09:00:04.000Z", with: "not-a-timestamp")
        let content =
            malformedFirst + "\n"
            + (try openCodeLine("e2", type: "working", seconds: 1, workspace: "/b", model: "B")) + "\n"
            + (try openCodeLine("e3", type: "permission.asked", seconds: 2, workspace: "/b", requestID: "p1"))
            + "\n"
            + malformedLast + "\n"
        try fixture.append(content, to: url)

        let first = makeOpenCodeTailer(fixture)
        let firstRecorder = EventRecorder(first.events())
        await first.refresh()
        _ = await firstRecorder.wait(forCount: 2)
        let checkpoints = await first.checkpoints()
        #expect(checkpoints.first?.pendingPermissionDates?["p1"] != nil)
        await first.shutdown()

        let second = makeOpenCodeTailer(fixture, checkpoints: checkpoints)
        let secondRecorder = EventRecorder(second.events())
        await second.refresh()
        let resumed = await secondRecorder.wait(forCount: 2)
        let descriptor = try #require(appeared(in: resumed).first)
        #expect(descriptor.projectPath == "/b")
        #expect(descriptor.modelName == "B")
        #expect(statusActivities(in: resumed) == [.waitingForYou])
        await second.shutdown()
    }

    @Test func resolvedWaitAndNewerTurnInSameBatchResumesWorking() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        let tailer = makeOpenCodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        try fixture.append(
            try openCodeLine("e1", type: "working", seconds: 0, model: "example-model") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        try fixture.append(
            try openCodeLine("e2", type: "permission.asked", seconds: 10, requestID: "p1") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)

        try fixture.append(
            try openCodeLine("e3", type: "permission.replied", seconds: 12, requestID: "p1") + "\n"
                + openCodeLine("e4", type: "usage", seconds: 13, model: "example-model", input: 10) + "\n",
            to: url
        )
        await tailer.refresh()
        let events = await recorder.wait(forCount: 5)
        #expect(statusActivities(in: events).last == .working)
        let expectedDate = try #require(TranscriptTimestamp.parse("2026-12-21T09:00:13.000Z"))
        guard case .status(_, .working, let occurredAt) = events.last else {
            Issue.record("expected a working status after the resolved wait")
            await tailer.shutdown()
            return
        }
        #expect(occurredAt == expectedDate)
        await tailer.shutdown()
    }

    @Test func endedSessionWithUnresolvedWaitStaysWaiting() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        let tailer = makeOpenCodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        try fixture.append(
            try openCodeLine("e1", type: "working", seconds: 0, model: "example-model") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        try fixture.append(
            try openCodeLine("e2", type: "permission.asked", seconds: 10, requestID: "p1") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)

        fixture.clock.advance(by: TailerDefaults.sessionEndedIdleSeconds + 1)
        await tailer.refresh()
        let afterIdle = await recorder.wait(forCount: 4, timeout: .milliseconds(120))
        #expect(afterIdle.count == 3)
        #expect(ended(in: afterIdle).isEmpty)

        try fixture.append(
            try openCodeLine("e3", type: "usage", seconds: 30, model: "example-model", input: 10) + "\n",
            to: url
        )
        await tailer.refresh()
        let events = await recorder.wait(forCount: 5)
        #expect(ended(in: events).isEmpty)
        #expect(appeared(in: events).count == 1)
        #expect(statusActivities(in: events).last == .waitingForYou)
        await tailer.shutdown()
    }

    @Test func checkpointOnlyWatermarkPreservesNewerEvidence() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        try fixture.append("\n", to: url)
        let probe = makeOpenCodeTailer(fixture)
        await probe.refresh()
        let path = try #require(await probe.checkpoints().first?.path)
        await probe.shutdown()

        let watermark = try #require(TranscriptTimestamp.parse("2026-12-21T09:00:25.000Z"))
        let checkpoint = TailerCheckpoint(path: path, offset: 0, lastActivityDate: watermark)
        let tailer = makeOpenCodeTailer(fixture, checkpoints: [checkpoint])
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        #expect(await tailer.checkpoints().first?.lastActivityDate == watermark)

        try fixture.append(try openCodeLine("e1", type: "failed", seconds: 20) + "\n", to: url)
        await tailer.refresh()
        let events = await recorder.wait(forCount: 1, timeout: .milliseconds(120))
        #expect(events.isEmpty)
        await tailer.shutdown()
    }

    @Test func checkpointRecoveryPreservesPendingQuestion() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.sessionURL(session: "question-session")
        try fixture.append(
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"AskUserQuestion","id":"q1"}]}}"#
                + "\n",
            to: url
        )

        let first = makeTailer(fixture)
        let firstRecorder = EventRecorder(first.events())
        await first.refresh()
        _ = await firstRecorder.wait(forCount: 2)
        let checkpoints = await first.checkpoints()
        #expect(checkpoints.first?.pendingQuestion?.requestID == "q1")
        await first.shutdown()

        let second = makeTailer(fixture, checkpoints: checkpoints)
        let secondRecorder = EventRecorder(second.events())
        await second.refresh()
        let resumed = await secondRecorder.wait(forCount: 2)
        #expect(appeared(in: resumed).count == 1)
        #expect(statusActivities(in: resumed) == [.waitingForYou])

        try fixture.append(
            #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"q1"}]}}"# + "\n",
            to: url
        )
        await second.refresh()
        let resolved = await secondRecorder.wait(forCount: 3)
        #expect(statusActivities(in: resolved).last == .working)
        await second.shutdown()
    }

    @Test func checkpointRecoveryPreservesAndReconstructsUnresolvedWait() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        let opening =
            try openCodeLine("e1", type: "working", seconds: 0, model: "example-model") + "\n"
            + openCodeLine("e2", type: "permission.asked", seconds: 1, requestID: "p1") + "\n"
        try fixture.append(opening, to: url)

        let first = makeOpenCodeTailer(fixture)
        let firstRecorder = EventRecorder(first.events())
        await first.refresh()
        _ = await firstRecorder.wait(forCount: 2)
        let checkpoints = await first.checkpoints()
        #expect(checkpoints.first?.pendingPermissionDates?["p1"] != nil)
        await first.shutdown()

        try fixture.append(
            try openCodeLine("e3", type: "permission.replied", seconds: 3, requestID: "p1") + "\n", to: url)
        let second = makeOpenCodeTailer(fixture, checkpoints: checkpoints)
        let secondRecorder = EventRecorder(second.events())
        await second.refresh()
        let resumed = await secondRecorder.wait(forCount: 2)
        #expect(statusActivities(in: resumed).last == .working)
        await second.shutdown()

        let fixture2 = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture2.remove() }
        let url2 = fixture2.openCodeSessionURL()
        try fixture2.append(opening, to: url2)
        let seeded = makeOpenCodeTailer(fixture2)
        let seededRecorder = EventRecorder(seeded.events())
        await seeded.refresh()
        _ = await seededRecorder.wait(forCount: 2)
        let saved = try #require(await seeded.checkpoints().first)
        await seeded.shutdown()
        let offsetOnly = TailerCheckpoint(path: saved.path, offset: saved.offset)

        try fixture2.append(
            try openCodeLine("e3", type: "permission.replied", seconds: 3, requestID: "p1") + "\n", to: url2)
        let reconstructed = makeOpenCodeTailer(fixture2, checkpoints: [offsetOnly])
        let reconstructedRecorder = EventRecorder(reconstructed.events())
        await reconstructed.refresh()
        let recovered = await reconstructedRecorder.wait(forCount: 2)
        #expect(statusActivities(in: recovered).last == .working)
        await reconstructed.shutdown()
    }
}
