import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

@Suite("Transcript permission checkpoints")
struct TranscriptPermissionCheckpointTests {
    @Test func restoredPendingWaitIsPublishedOnResume() async throws {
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
        await first.shutdown()

        let second = makeOpenCodeTailer(fixture, checkpoints: checkpoints)
        let secondRecorder = EventRecorder(second.events())
        await second.refresh()
        let resumed = await secondRecorder.wait(forCount: 2)
        #expect(appeared(in: resumed).count == 1)
        #expect(statusActivities(in: resumed) == [.waitingForYou])
        let expectedDate = try #require(TranscriptTimestamp.parse("2026-12-21T09:00:01.000Z"))
        guard case .status(_, .waitingForYou, let occurredAt) = resumed.last else {
            Issue.record("expected a waiting status on resume")
            await second.shutdown()
            return
        }
        #expect(occurredAt == expectedDate)

        try fixture.append(
            try openCodeLine("e3", type: "permission.replied", seconds: 3, requestID: "p1") + "\n", to: url)
        await second.refresh()
        let resolved = await secondRecorder.wait(forCount: 3)
        #expect(statusActivities(in: resolved).last == .working)
        await second.shutdown()
    }

    @Test func checkpointResumeRecoversLatestOpenCodeModelAndWorkspace() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        let opening =
            try openCodeLine("e1", type: "working", seconds: 0, workspace: "/a", model: "A") + "\n"
            + openCodeLine("e2", type: "working", seconds: 1, workspace: "/b", model: "B") + "\n"
            + openCodeLine("e3", type: "permission.asked", seconds: 2, workspace: "/b", requestID: "p1") + "\n"
        try fixture.append(opening, to: url)

        let first = makeOpenCodeTailer(fixture)
        let firstRecorder = EventRecorder(first.events())
        await first.refresh()
        _ = await firstRecorder.wait(forCount: 2)
        let checkpoints = await first.checkpoints()
        await first.shutdown()

        let second = makeOpenCodeTailer(fixture, checkpoints: checkpoints)
        let secondRecorder = EventRecorder(second.events())
        await second.refresh()
        let resumed = await secondRecorder.wait(forCount: 2)
        let descriptor = try #require(appeared(in: resumed).first)
        #expect(descriptor.projectPath == "/b")
        #expect(descriptor.modelName == "B")
        #expect(statusActivities(in: resumed) == [.waitingForYou])

        try fixture.append(
            try openCodeLine("e4", type: "usage", seconds: 3, workspace: "/b", input: 10) + "\n", to: url)
        await second.refresh()
        let withTurn = await secondRecorder.wait(forCount: 3)
        #expect(turns(in: withTurn).last?.modelName == "B")
        await second.shutdown()
    }

    @Test func olderOutcomePreservesNewerPendingWait() async throws {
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
            try openCodeLine("e3", type: "usage", seconds: 25, model: "example-model", input: 10) + "\n",
            to: url
        )
        await tailer.refresh()
        _ = await recorder.wait(forCount: 5)
        try fixture.append(try openCodeLine("e4", type: "failed", seconds: 20) + "\n", to: url)
        await tailer.refresh()
        let afterStaleOutcome = await recorder.wait(forCount: 6, timeout: .milliseconds(120))
        #expect(afterStaleOutcome.count == 5)
        #expect(await tailer.checkpoints().first?.pendingPermissionDates?["p1"] != nil)
        #expect(statusActivities(in: afterStaleOutcome).last == .waitingForYou)

        try fixture.append(
            try openCodeLine("e5", type: "permission.replied", seconds: 26, requestID: "p1") + "\n", to: url)
        await tailer.refresh()
        let events = await recorder.wait(forCount: 6)
        #expect(statusActivities(in: events).last == .working)
        await tailer.shutdown()
    }

    @Test(arguments: ["usage-first", "failed-first"])
    func staleOutcomeInSameBatchPreservesNewerBatchEvidence(mode: String) async throws {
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

        let usage = try openCodeLine("e3", type: "usage", seconds: 25, model: "example-model", input: 10)
        let failed = try openCodeLine("e4", type: "failed", seconds: 20)
        let batch = mode == "usage-first" ? usage + "\n" + failed + "\n" : failed + "\n" + usage + "\n"
        try fixture.append(batch, to: url)
        await tailer.refresh()
        let events = await recorder.wait(forCount: 5)
        let outcomes = events.compactMap { event -> RunOutcome? in
            if case .runOutcome(let outcome) = event { return outcome }
            return nil
        }
        #expect(outcomes.isEmpty)
        #expect(await tailer.checkpoints().first?.pendingPermissionDates?["p1"] != nil)
        #expect(statusActivities(in: events).last == .waitingForYou)
        await tailer.shutdown()
    }

    @Test func checkpointWatermarkPreservesNewerEvidenceAcrossRestart() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        let first = makeOpenCodeTailer(fixture)
        let firstRecorder = EventRecorder(first.events())

        try fixture.append(
            try openCodeLine("e1", type: "working", seconds: 0, model: "example-model") + "\n", to: url)
        await first.refresh()
        _ = await firstRecorder.wait(forCount: 2)
        try fixture.append(
            try openCodeLine("e2", type: "permission.asked", seconds: 10, requestID: "p1") + "\n", to: url)
        await first.refresh()
        _ = await firstRecorder.wait(forCount: 3)
        try fixture.append(
            try openCodeLine("e3", type: "usage", seconds: 25, model: "example-model", input: 10) + "\n",
            to: url
        )
        await first.refresh()
        _ = await firstRecorder.wait(forCount: 5)
        let checkpoints = await first.checkpoints()
        await first.shutdown()

        let second = makeOpenCodeTailer(fixture, checkpoints: checkpoints)
        let secondRecorder = EventRecorder(second.events())
        await second.refresh()
        let resumed = await secondRecorder.wait(forCount: 2)
        let expectedDate = try #require(TranscriptTimestamp.parse("2026-12-21T09:00:25.000Z"))
        guard case .status(_, .waitingForYou, let occurredAt) = resumed.last else {
            Issue.record("expected restored waiting at the checkpoint watermark")
            await second.shutdown()
            return
        }
        #expect(occurredAt == expectedDate)

        try fixture.append(try openCodeLine("e4", type: "failed", seconds: 20) + "\n", to: url)
        await second.refresh()
        let afterStaleOutcome = await secondRecorder.wait(forCount: 3, timeout: .milliseconds(120))
        #expect(afterStaleOutcome.count == 2)
        #expect(await second.checkpoints().first?.pendingPermissionDates?["p1"] != nil)

        try fixture.append(
            try openCodeLine("e5", type: "permission.replied", seconds: 26, requestID: "p1") + "\n", to: url)
        await second.refresh()
        let resolved = await secondRecorder.wait(forCount: 3)
        #expect(statusActivities(in: resolved).last == .working)
        await second.shutdown()
    }

    @Test func checkpointRestoresIndependentCandidateAndQuestionFields() async throws {
        let questionFixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { questionFixture.remove() }
        let questionURL = questionFixture.sessionURL(session: "question-only")
        try questionFixture.append("\n", to: questionURL)
        let questionProbe = makeTailer(questionFixture)
        await questionProbe.refresh()
        let questionPath = try #require(await questionProbe.checkpoints().first?.path)
        await questionProbe.shutdown()
        let questionDate = OpenCodeFixtures.referenceDate
        let questionCheckpoint = TailerCheckpoint(
            path: questionPath,
            offset: 0,
            pendingQuestion: TailerCheckpoint.PendingQuestion(
                date: questionDate, requestID: "q1", concurrent: false, model: "claude-sonnet"
            )
        )
        let questionTailer = makeTailer(questionFixture, checkpoints: [questionCheckpoint])
        let questionRecorder = EventRecorder(questionTailer.events())
        await questionTailer.refresh()
        let questionEvents = await questionRecorder.wait(forCount: 2)
        let questionDescriptor = try #require(appeared(in: questionEvents).first)
        #expect(questionDescriptor.modelName == "claude-sonnet")
        #expect(statusActivities(in: questionEvents) == [.waitingForYou])
        await questionTailer.shutdown()

        let candidateFixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { candidateFixture.remove() }
        let candidateURL = candidateFixture.openCodeSessionURL()
        try candidateFixture.append("\n", to: candidateURL)
        let candidateProbe = makeOpenCodeTailer(candidateFixture)
        await candidateProbe.refresh()
        let candidatePath = try #require(await candidateProbe.checkpoints().first?.path)
        await candidateProbe.shutdown()
        let candidateDate = try #require(
            TranscriptTimestamp.parse("2026-12-21T09:00:10.000Z")
        )
        let candidateCheckpoint = TailerCheckpoint(
            path: candidatePath,
            offset: 0,
            candidatePermissionDates: ["p1": candidateDate]
        )
        let candidateTailer = makeOpenCodeTailer(candidateFixture, checkpoints: [candidateCheckpoint])
        let candidateRecorder = EventRecorder(candidateTailer.events())
        await candidateTailer.refresh()
        candidateFixture.clock.advance(by: TailerDefaults.permissionCandidateGraceSeconds + 0.5)
        await candidateTailer.refresh()
        let candidateEvents = await candidateRecorder.wait(forCount: 2)
        #expect(statusActivities(in: candidateEvents) == [.waitingForYou])
        await candidateTailer.shutdown()
    }
}
