import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

private func openCodeLine(
    _ id: String,
    type: String,
    seconds: Double,
    sessionID: String = OpenCodeFixtures.sessionID,
    workspace: String = OpenCodeFixtures.workspace,
    requestID: String? = nil,
    model: String? = nil,
    input: Int? = nil,
    output: Int? = nil,
    cacheRead: Int? = nil
) throws -> String {
    let timestamp = String(format: "2026-12-21T09:00:%06.3fZ", seconds)
    var record: [String: Any] = [
        "version": 1,
        "id": id,
        "sessionID": sessionID,
        "timestamp": timestamp,
        "type": type,
        "workspace": workspace,
    ]
    if let requestID { record["requestID"] = requestID }
    if let model { record["model"] = model }
    if let input { record["inputTokens"] = input }
    if let output { record["outputTokens"] = output }
    if let cacheRead { record["cacheReadTokens"] = cacheRead }
    let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
    return String(bytes: data, encoding: .utf8) ?? ""
}

func statusActivities(in events: [TailerEvent]) -> [TranscriptActivity] {
    events.compactMap { event in
        guard case .status(_, let activity, _) = event else { return nil }
        return activity
    }
}

func makeOpenCodeTailer(
    _ fixture: TailerFixture,
    checkpoints: [TailerCheckpoint] = []
) -> TranscriptTailer {
    TranscriptTailer(
        sources: [.opencode(root: fixture.openCodeRoot)],
        checkpoints: checkpoints,
        clock: { fixture.clock.now() }
    )
}

func makeCopilotTailer(
    _ fixture: TailerFixture,
    checkpoints: [TailerCheckpoint] = []
) -> TranscriptTailer {
    TranscriptTailer(
        sources: [.copilotCLI(root: fixture.copilotRoot)],
        checkpoints: checkpoints,
        clock: { fixture.clock.now() }
    )
}

@Suite("Transcript permissions and activity")
struct TranscriptPermissionTests {
    @Test func sharedOpenCodeFixtureFeedsIncrementallyToIdle() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL(session: OpenCodeFixtures.sessionID)
        let tailer = makeOpenCodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        var expected = 0
        for line in OpenCodeFixtures.lines {
            try fixture.append(line + "\n", to: url)
            await tailer.refresh()
            let increment = (line.contains("\"type\":\"usage\"")) ? 1 : (line.contains("\"type\":\"working\"") ? 2 : 1)
            expected += increment
            _ = await recorder.wait(forCount: expected)
        }

        let events = recorder.recordedEvents()
        let descriptors = appeared(in: events)
        #expect(descriptors.count == 1)
        #expect(descriptors.first?.id == "ses_123")
        #expect(descriptors.first?.projectPath == "/example/project")
        #expect(descriptors.first?.modelName == "example-model")
        #expect(descriptors.first?.harness?.kind == .opencode)

        let recordedTurns = turns(in: events)
        #expect(recordedTurns.count == 1)
        #expect(recordedTurns.first?.eventID == "e4")
        #expect(recordedTurns.first?.inputTokens == 1_200)
        #expect(recordedTurns.first?.outputTokens == 340)
        #expect(recordedTurns.first?.cacheHitTokens == 800)

        let statuses = statusActivities(in: events)
        #expect(statuses == [.working, .waitingForYou, .working, .idle])
        #expect(
            events.last.map { event -> Bool in
                if case .status(_, .idle, _) = event { return true }
                return false
            } ?? false)
        await tailer.shutdown()
    }

    @Test func replayingTheResolvedOpenCodeFixtureAtLaunchRaisesNoWait() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL(session: OpenCodeFixtures.sessionID)
        try fixture.append(OpenCodeFixtures.fixture + "\n", to: url)

        let tailer = makeOpenCodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)
        let events = recorder.recordedEvents()

        #expect(statusActivities(in: events) == [.idle])
        #expect(appeared(in: events).count == 1)
        #expect(appeared(in: events).first?.isReplay == true)
        #expect(turns(in: events).count == 1)
        #expect(turns(in: events).first?.endsReplay == true)
        await tailer.shutdown()
    }

    @Test func duplicateRequestsUnrelatedActivityAndPartialRepliesPreserveTheWait() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        let tailer = makeOpenCodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        try fixture.append(try openCodeLine("e1", type: "working", seconds: 0, model: "example-model") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)

        try fixture.append(
            try openCodeLine("e2", type: "permission.asked", seconds: 1, requestID: "p1") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)
        #expect(statusActivities(in: recorder.recordedEvents()).last == .waitingForYou)

        let beforeDuplicate = recorder.recordedEvents().count
        try fixture.append(
            try openCodeLine("e3", type: "permission.asked", seconds: 2, requestID: "p1") + "\n", to: url)
        await tailer.refresh()
        let afterDuplicate = await recorder.wait(forCount: beforeDuplicate + 1, timeout: .milliseconds(120))
        #expect(afterDuplicate.count == beforeDuplicate)

        try fixture.append(try openCodeLine("e4", type: "working", seconds: 3, model: "example-model") + "\n", to: url)
        await tailer.refresh()
        let afterUnrelated = await recorder.wait(forCount: beforeDuplicate + 1, timeout: .milliseconds(120))
        #expect(afterUnrelated.count == beforeDuplicate)

        try fixture.append(
            try openCodeLine("e5", type: "permission.asked", seconds: 4, requestID: "p2") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: beforeDuplicate + 1)

        let beforePartial = recorder.recordedEvents().count
        try fixture.append(
            try openCodeLine("e6", type: "permission.replied", seconds: 5, requestID: "p1") + "\n", to: url)
        await tailer.refresh()
        let afterPartial = await recorder.wait(forCount: beforePartial + 1, timeout: .milliseconds(120))
        #expect(afterPartial.count == beforePartial)

        try fixture.append(
            try openCodeLine("e7", type: "permission.replied", seconds: 6, requestID: "p2") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: beforePartial + 1)
        #expect(statusActivities(in: recorder.recordedEvents()).last == .working)
        await tailer.shutdown()
    }

    @Test func olderReplayUnmatchedReplyAndIdleWithPendingWorkPreserveNewerEvidence() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        let tailer = makeOpenCodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        try fixture.append(try openCodeLine("e1", type: "working", seconds: 0, model: "example-model") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        try fixture.append(
            try openCodeLine("e2", type: "permission.asked", seconds: 10, requestID: "p1") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)
        let waitingCount = recorder.recordedEvents().count

        try fixture.append(
            try openCodeLine("e3", type: "permission.replied", seconds: 5, requestID: "p1") + "\n", to: url)
        try fixture.append(try openCodeLine("e4", type: "idle", seconds: 9) + "\n", to: url)
        try fixture.append(
            try openCodeLine("e5", type: "permission.replied", seconds: 12, requestID: "other") + "\n", to: url)
        try fixture.append(try openCodeLine("e6", type: "working", seconds: 11, model: "example-model") + "\n", to: url)
        await tailer.refresh()
        let stillWaiting = await recorder.wait(forCount: waitingCount + 1, timeout: .milliseconds(150))
        #expect(stillWaiting.count == waitingCount)
        #expect(await tailer.capabilities(forSession: OpenCodeFixtures.sessionID)?.providesUsage == true)

        try fixture.append(
            try openCodeLine("e7", type: "permission.replied", seconds: 13, requestID: "p1") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: waitingCount + 1)
        #expect(statusActivities(in: recorder.recordedEvents()).last == .working)

        try fixture.append(try openCodeLine("e8", type: "idle", seconds: 20) + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: waitingCount + 2)
        let afterIdle = recorder.recordedEvents().count
        try fixture.append(try openCodeLine("e9", type: "working", seconds: 15) + "\n", to: url)
        await tailer.refresh()
        let afterOlderStart = await recorder.wait(forCount: afterIdle + 1, timeout: .milliseconds(120))
        #expect(afterOlderStart.count == afterIdle)
        #expect(statusActivities(in: afterOlderStart).last == .idle)
        await tailer.shutdown()
    }

    @Test func terminalFailureAndCancellationClearPendingPermissions() async throws {
        for (type, expected) in [("failed", RunOutcome.Kind.failed), ("cancelled", RunOutcome.Kind.cancelled)] {
            let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
            defer { fixture.remove() }
            let url = fixture.openCodeSessionURL()
            let tailer = makeOpenCodeTailer(fixture)
            let recorder = EventRecorder(tailer.events())

            try fixture.append(
                try openCodeLine("e1", type: "working", seconds: 0, model: "example-model") + "\n", to: url)
            try fixture.append(
                try openCodeLine("e2", type: "permission.asked", seconds: 1, requestID: "p1") + "\n", to: url)
            await tailer.refresh()
            _ = await recorder.wait(forCount: 2)

            try fixture.append(
                try openCodeLine("e3", type: type, seconds: 2, model: "example-model", input: 10) + "\n",
                to: url
            )
            try fixture.append(
                try openCodeLine("e4", type: "permission.replied", seconds: 3, requestID: "p1") + "\n", to: url)
            await tailer.refresh()
            _ = await recorder.wait(forCount: 3)

            let events = recorder.recordedEvents()
            let outcomes = events.compactMap { event -> RunOutcome? in
                if case .runOutcome(let outcome) = event { return outcome }
                return nil
            }
            #expect(outcomes.map(\.kind) == [expected])
            #expect(turns(in: events).isEmpty)
            #expect(statusActivities(in: events).last == .waitingForYou)
            await tailer.shutdown()
        }
    }

    @Test(arguments: ["truncate", "replace"])
    func fileRewriteClearsStaleRequestTracking(mode: String) async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL()
        let tailer = makeOpenCodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        try fixture.append(
            try openCodeLine("e1", type: "working", seconds: 0, model: "example-model") + "\n", to: url)
        try fixture.append(
            try openCodeLine("e2", type: "permission.asked", seconds: 1, requestID: "p1") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)

        let replacement = try openCodeLine("n1", type: "working", seconds: 0, model: "example-model") + "\n"
        if mode == "truncate" {
            try fixture.truncate(to: replacement, at: url)
        } else {
            try fixture.replaceFile(at: url, with: replacement)
        }
        await tailer.refresh()
        _ = await recorder.wait(forCount: 4)

        try fixture.append(
            try openCodeLine("n2", type: "permission.replied", seconds: 1, requestID: "p1") + "\n", to: url)
        try fixture.append(try openCodeLine("n3", type: "idle", seconds: 2) + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 5)
        #expect(statusActivities(in: recorder.recordedEvents()).last == .idle)
        await tailer.shutdown()
    }

    @Test func recordsFromAnotherSessionAreRejected() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.openCodeSessionURL(session: OpenCodeFixtures.sessionID)
        let tailer = makeOpenCodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        try fixture.append(
            try openCodeLine("e1", type: "working", seconds: 0, model: "example-model") + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)

        try fixture.append(
            try openCodeLine(
                "other-1", type: "permission.asked", seconds: 1, sessionID: "ses_other", requestID: "p1"
            ) + "\n" + openCodeLine(
                "other-2", type: "usage", seconds: 2, sessionID: "ses_other", model: "other-model", input: 10
            ) + "\n" + openCodeLine(
                "other-3", type: "idle", seconds: 3, sessionID: "ses_other"
            ) + "\n",
            to: url
        )
        await tailer.refresh()
        let afterMismatch = await recorder.wait(forCount: 3, timeout: .milliseconds(120))
        #expect(afterMismatch.count == 2)

        try fixture.append(try openCodeLine("e4", type: "idle", seconds: 4) + "\n", to: url)
        await tailer.refresh()
        let events = await recorder.wait(forCount: 3)
        #expect(statusActivities(in: events) == [.working, .idle])
        #expect(turns(in: events).isEmpty)
        await tailer.shutdown()
    }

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
