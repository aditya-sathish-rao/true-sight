import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

private enum OpenCodeFixtures {
    static let timestamp = "2026-12-21T09:00:00.000Z"

    static func line(
        version: Int = 1,
        id: String = "evt_1",
        sessionID: String = "ses_123",
        timestamp: String = timestamp,
        type: String,
        workspace: String? = "/Users/dev/opencode",
        model: String? = "deepseek-v4",
        requestID: String? = nil,
        input: Int? = nil,
        output: Int? = nil,
        cacheRead: Int? = nil
    ) throws -> String {
        var record: [String: Any] = [
            "version": version,
            "id": id,
            "sessionID": sessionID,
            "timestamp": timestamp,
            "type": type,
        ]
        if let workspace { record["workspace"] = workspace }
        if let model { record["model"] = model }
        if let requestID { record["requestID"] = requestID }
        if let input { record["inputTokens"] = input }
        if let output { record["outputTokens"] = output }
        if let cacheRead { record["cacheReadTokens"] = cacheRead }
        let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}

private func opencodeStatuses(_ events: [TailerEvent], session: String = "ses_123") -> [TranscriptActivity] {
    events.compactMap { event in
        guard case .status(let id, let activity, _) = event, id == session else { return nil }
        return activity
    }
}

private func opencodeTailer(_ fixture: TailerFixture) -> TranscriptTailer {
    TranscriptTailer(sources: [.opencode(root: fixture.opencodeRoot)], clock: { fixture.clock.now() })
}

struct OpenCodeTailerTests {
    @Test func replacementReopensSession() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.opencodeSessionURL(session: "ses_123")
        try fixture.append(try OpenCodeFixtures.line(type: "idle") + "\n", to: url)
        let tailer = opencodeTailer(fixture)
        let stream = tailer.events()
        await tailer.refresh()
        try (OpenCodeFixtures.line(type: "working") + "\n").write(to: url, atomically: true, encoding: .utf8)
        await tailer.refresh()
        await tailer.shutdown()
        let events = await stream.reduce(into: [TailerEvent]()) { $0.append($1) }
        #expect(opencodeStatuses(events) == [.idle, .working])
    }

    @Test(arguments: [true, false])
    func usagePreservesWaitUntilLateReply(separateRefresh: Bool) async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.opencodeSessionURL(session: "ses_123")
        let tailer = opencodeTailer(fixture)
        let stream = tailer.events()
        try fixture.append(try OpenCodeFixtures.line(type: "permission.asked", requestID: "p") + "\n", to: url)
        if separateRefresh { await tailer.refresh() }
        try fixture.append(
            try OpenCodeFixtures.line(
                id: "usage", timestamp: "2026-12-21T09:00:01.000Z", type: "usage", input: 10
            ) + "\n", to: url)
        await tailer.refresh()
        fixture.clock.advance(by: 601)
        await tailer.refresh()
        try fixture.append(
            try OpenCodeFixtures.line(
                id: "reply", timestamp: "2026-12-21T09:10:02.000Z", type: "permission.replied", requestID: "p"
            ) + "\n", to: url)
        await tailer.refresh()
        await tailer.shutdown()
        let events = await stream.reduce(into: [TailerEvent]()) { $0.append($1) }
        let afterUsage = events.drop { event in
            if case .turnAppended = event { return false }
            return true
        }
        #expect(opencodeStatuses(Array(afterUsage)) == [.waitingForYou, .working])
    }

}

extension OpenCodeTailerTests {
    @Test func workingCreatesSessionBeforeAnyMeteredEvent() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        try fixture.append(
            try OpenCodeFixtures.line(id: "evt-work", type: "working") + "\n",
            to: fixture.opencodeSessionURL(session: "ses_123")
        )
        let tailer = opencodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        let events = await recorder.wait(forCount: 2)
        let descriptor = try #require(appeared(in: events).first)
        #expect(descriptor.id == "ses_123")
        #expect(descriptor.projectPath == "/Users/dev/opencode")
        #expect(descriptor.modelName == "deepseek-v4")
        #expect(descriptor.harness?.kind == .opencode)
        #expect(opencodeStatuses(events).last == .working)
        #expect(turns(in: events).isEmpty)
        await tailer.shutdown()
    }

    @Test func permissionAskWaitsAndMatchingReplyReturnsToWorking() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.opencodeSessionURL(session: "ses_123")
        try fixture.append(
            try OpenCodeFixtures.line(id: "evt-work", type: "working") + "\n"
                + OpenCodeFixtures.line(
                    id: "evt-ask", timestamp: "2026-12-21T09:00:01.000Z", type: "permission.asked",
                    requestID: "per_123"
                ) + "\n",
            to: url
        )
        let tailer = opencodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        #expect(opencodeStatuses(recorder.recordedEvents()).last == .waitingForYou)

        try fixture.append(
            try OpenCodeFixtures.line(
                id: "evt-other", timestamp: "2026-12-21T09:00:02.000Z", type: "permission.replied",
                requestID: "per_other"
            ) + "\n",
            to: url
        )
        await tailer.refresh()
        #expect(opencodeStatuses(recorder.recordedEvents()).last == .waitingForYou)

        try fixture.append(
            try OpenCodeFixtures.line(
                id: "evt-reply", timestamp: "2026-12-21T09:00:03.000Z", type: "permission.replied",
                requestID: "per_123"
            ) + "\n",
            to: url
        )
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)
        #expect(opencodeStatuses(recorder.recordedEvents()).last == .working)
        await tailer.shutdown()
    }

    @Test func twoOutstandingPermissionsStayWaitingUntilBothResolve() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.opencodeSessionURL(session: "ses_123")
        try fixture.append(
            try OpenCodeFixtures.line(id: "evt-work", type: "working") + "\n"
                + OpenCodeFixtures.line(
                    id: "evt-a", timestamp: "2026-12-21T09:00:01.000Z", type: "permission.asked",
                    requestID: "per-a"
                ) + "\n"
                + OpenCodeFixtures.line(
                    id: "evt-b", timestamp: "2026-12-21T09:00:02.000Z", type: "permission.asked",
                    requestID: "per-b"
                ) + "\n",
            to: url
        )
        let tailer = opencodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        #expect(opencodeStatuses(recorder.recordedEvents()).last == .waitingForYou)

        try fixture.append(
            try OpenCodeFixtures.line(
                id: "evt-reply-a", timestamp: "2026-12-21T09:00:03.000Z", type: "permission.replied",
                requestID: "per-a"
            ) + "\n",
            to: url
        )
        await tailer.refresh()
        #expect(opencodeStatuses(recorder.recordedEvents()).last == .waitingForYou)

        try fixture.append(
            try OpenCodeFixtures.line(
                id: "evt-reply-b", timestamp: "2026-12-21T09:00:04.000Z", type: "permission.replied",
                requestID: "per-b"
            ) + "\n",
            to: url
        )
        await tailer.refresh()
        _ = await recorder.wait(forCount: 4)
        #expect(opencodeStatuses(recorder.recordedEvents()).last == .working)
        await tailer.shutdown()
    }

    @Test func explicitIdleClearsActivityAndNewWorkResumesIt() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.opencodeSessionURL(session: "ses_123")
        try fixture.append(
            try OpenCodeFixtures.line(id: "evt-work", type: "working") + "\n"
                + OpenCodeFixtures.line(
                    id: "evt-idle", timestamp: "2026-12-21T09:00:01.000Z", type: "idle"
                ) + "\n",
            to: url
        )
        let tailer = opencodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        let events = await recorder.wait(forCount: 2)
        #expect(opencodeStatuses(events).last == .idle)

        try fixture.append(
            try OpenCodeFixtures.line(
                id: "evt-work-2", timestamp: "2026-12-21T09:00:02.000Z", type: "working"
            ) + "\n",
            to: url
        )
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)
        #expect(opencodeStatuses(recorder.recordedEvents()).last == .working)
        await tailer.shutdown()
    }

    @Test func missingAndDuplicateUsageNeverInventTokens() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.opencodeSessionURL(session: "ses_123")
        try fixture.append(
            try OpenCodeFixtures.line(id: "evt-work", type: "working") + "\n"
                + OpenCodeFixtures.line(id: "evt-empty", type: "usage") + "\n"
                + OpenCodeFixtures.line(
                    id: "evt-usage", type: "usage", input: 1200, output: 340, cacheRead: 800
                ) + "\n"
                + OpenCodeFixtures.line(
                    id: "evt-usage", type: "usage", input: 1200, output: 340, cacheRead: 800
                ) + "\n",
            to: url
        )
        let tailer = opencodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        let recorded = turns(in: recorder.recordedEvents())
        #expect(recorded.count == 1)
        #expect(recorded.first?.inputTokens == 1200)
        #expect(recorded.first?.outputTokens == 340)
        #expect(recorded.first?.cacheHitTokens == 800)
        #expect(recorded.first?.currentContextTokens == 2000)
        #expect(recorded.first?.turnProviderReportedUSD == nil)
        await tailer.shutdown()
    }

    @Test func invalidVersionsAndCorruptLinesDoNotBlockLaterRecords() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        try fixture.append(
            "not json\n"
                + (try OpenCodeFixtures.line(version: 2, id: "evt-v2", type: "working") + "\n")
                + (try OpenCodeFixtures.line(id: "evt-work", type: "working") + "\n"),
            to: fixture.opencodeSessionURL(session: "ses_123")
        )
        let tailer = opencodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        let events = await recorder.wait(forCount: 2)
        #expect(appeared(in: events).count == 1)
        #expect(opencodeStatuses(events).last == .working)
        await tailer.shutdown()
    }

}

extension OpenCodeTailerTests {
    @Test func checkpointResumeDoesNotReplayUsage() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.opencodeSessionURL(session: "ses_123")
        try fixture.append(
            try OpenCodeFixtures.line(id: "evt-work", type: "working") + "\n"
                + OpenCodeFixtures.line(id: "evt-usage-1", type: "usage", input: 100, output: 10) + "\n",
            to: url
        )
        let first = opencodeTailer(fixture)
        let firstRecorder = EventRecorder(first.events())
        await first.refresh()
        _ = await firstRecorder.wait(forCount: 2)
        #expect(turns(in: firstRecorder.recordedEvents()).count == 1)
        let checkpoints = await first.checkpoints()
        await first.shutdown()

        try fixture.append(
            try OpenCodeFixtures.line(
                id: "evt-usage-2", timestamp: "2026-12-21T09:00:05.000Z", type: "usage",
                input: 50, output: 5
            ) + "\n",
            to: url
        )
        let second = TranscriptTailer(
            sources: [.opencode(root: fixture.opencodeRoot)],
            checkpoints: checkpoints,
            clock: { fixture.clock.now() }
        )
        let secondRecorder = EventRecorder(second.events())
        await second.refresh()
        let events = await secondRecorder.wait(forCount: 2)
        let recorded = turns(in: events)
        #expect(recorded.count == 1)
        #expect(recorded.first?.eventID == "evt-usage-2")
        #expect(recorded.first?.inputTokens == 50)
        await second.shutdown()
    }

    @Test func recordSessionCannotCrossContaminateAnotherFile() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        try fixture.append(
            try OpenCodeFixtures.line(id: "evt-wrong", sessionID: "ses_other", type: "working") + "\n"
                + OpenCodeFixtures.line(id: "evt-right", sessionID: "ses_123", type: "idle") + "\n",
            to: fixture.opencodeSessionURL(session: "ses_123")
        )
        let tailer = opencodeTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        let events = await recorder.wait(forCount: 2)
        #expect(appeared(in: events).map(\.id) == ["ses_123"])
        #expect(opencodeStatuses(events) == [.idle])
        await tailer.shutdown()
    }

    @Test func failuresAndCancellationsAreExplicitOutcomes() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.opencodeSessionURL(session: "ses_123")
        try fixture.append(
            try OpenCodeFixtures.line(id: "evt-work", type: "working") + "\n"
                + OpenCodeFixtures.line(
                    id: "evt-fail", timestamp: "2026-12-21T09:00:01.000Z", type: "failed"
                ) + "\n"
                + OpenCodeFixtures.line(
                    id: "evt-cancel", timestamp: "2026-12-21T09:00:02.000Z", type: "cancelled"
                ) + "\n",
            to: url
        )
        let tailer = opencodeTailer(fixture)
        let stream = tailer.events()
        await tailer.refresh()
        await tailer.shutdown()
        var outcomes: [RunOutcome.Kind] = []
        for await event in stream {
            if case .runOutcome(let outcome) = event { outcomes.append(outcome.kind) }
        }
        #expect(outcomes == [.failed, .cancelled])
    }
}
