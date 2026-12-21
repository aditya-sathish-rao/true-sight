import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

func openCodeLine(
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
            ) + "\n"
                + openCodeLine(
                    "other-2", type: "usage", seconds: 2, sessionID: "ses_other", model: "other-model", input: 10
                ) + "\n"
                + openCodeLine(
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
}
