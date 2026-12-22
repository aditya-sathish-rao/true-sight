import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

private func copilotMetadataChangeOpening() throws -> String {
    try [
        CopilotFixtures.sessionStart(cwd: "/a", model: "A"),
        CopilotFixtures.event(
            id: "evt-context",
            type: "session.context_changed",
            timestamp: CopilotFixtures.secondTimestamp,
            data: ["context": ["cwd": "/b"]]
        ),
        CopilotFixtures.event(
            id: "evt-model",
            type: "session.model_change",
            timestamp: CopilotFixtures.thirdTimestamp,
            data: ["newModel": "B"]
        ),
        CopilotFixtures.permissionRequested(
            "p1", timestamp: CopilotFixtures.fourthTimestamp
        ),
    ].joined(separator: "\n") + "\n"
}

private func copilotModelLessUsageEvent() throws -> String {
    try CopilotFixtures.event(
        id: "evt-usage",
        type: "session.usage_record",
        timestamp: CopilotFixtures.fifthTimestamp,
        data: [
            "usage": [
                "apiCallId": "call-2",
                "inputTokens": 10,
                "outputTokens": 2,
            ]
        ]
    )
}

@Suite("Copilot permission session recovery")
struct CopilotPermissionSessionTests {
    @Test func checkpointResumeRecoversLatestCopilotModelAndWorkspace() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL()
        let tailer = makeCopilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        let opening = try copilotMetadataChangeOpening()
        try fixture.append(opening, to: url)
        await tailer.refresh()
        fixture.clock.advance(by: TailerDefaults.permissionCandidateGraceSeconds + 0.5)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        let checkpoints = await tailer.checkpoints()
        #expect(checkpoints.first?.pendingPermissionDates?["p1"] != nil)
        await tailer.shutdown()

        let resumed = makeCopilotTailer(fixture, checkpoints: checkpoints)
        let resumedRecorder = EventRecorder(resumed.events())
        await resumed.refresh()
        let events = await resumedRecorder.wait(forCount: 2)
        let descriptor = try #require(appeared(in: events).first)
        #expect(descriptor.projectPath == "/b")
        #expect(descriptor.modelName == "B")
        #expect(statusActivities(in: events) == [.waitingForYou])

        let modelLessUsage = try copilotModelLessUsageEvent()
        try fixture.append(modelLessUsage + "\n", to: url)
        await resumed.refresh()
        let withTurn = await resumedRecorder.wait(forCount: 3)
        #expect(turns(in: withTurn).last?.modelName == "B")
        await resumed.shutdown()
    }

    @Test func copilotCacheWriteTokensAreNotCacheHits() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL()
        let tailer = makeCopilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        try fixture.append(
            try [
                CopilotFixtures.sessionStart(),
                CopilotFixtures.usageRecord(cacheRead: 800, cacheWrite: 500),
            ].joined(separator: "\n") + "\n",
            to: url
        )
        await tailer.refresh()
        let events = await recorder.wait(forCount: 2)
        let recorded = try #require(turns(in: events).first)
        #expect(recorded.cacheHitTokens == 800)
        #expect(recorded.currentContextTokens == 2_500)
        await tailer.shutdown()
    }

    @Test func oldTranscriptEndingInPermissionRequestIsNotReconstructed() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL()
        try fixture.append(
            try [
                CopilotFixtures.sessionStart(),
                CopilotFixtures.turnStart(),
                CopilotFixtures.permissionRequested("p1"),
            ].joined(separator: "\n") + "\n",
            to: url
        )
        let oldDate = fixture.clock.now()
            .addingTimeInterval(-TailerDefaults.sessionEndedIdleSeconds - 60)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: url.path)

        let tailer = makeCopilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        fixture.clock.advance(by: TailerDefaults.permissionCandidateGraceSeconds + 0.5)
        await tailer.refresh()
        let events = await recorder.wait(forCount: 1, timeout: .milliseconds(150))
        #expect(events.isEmpty)
        await tailer.shutdown()
    }

    @Test func copilotUnresolvedPermissionIsConfirmedAfterAGraceAndSurvivesTurns() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL()
        let tailer = makeCopilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        try fixture.append(
            try [CopilotFixtures.sessionStart(), CopilotFixtures.turnStart()].joined(separator: "\n") + "\n",
            to: url
        )
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)

        try fixture.append(try CopilotFixtures.permissionRequested("p1") + "\n", to: url)
        await tailer.refresh()
        fixture.clock.advance(by: TailerDefaults.permissionCandidateGraceSeconds + 0.5)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)
        #expect(statusActivities(in: recorder.recordedEvents()).last == .waitingForYou)

        let waitingEvents = recorder.recordedEvents().count
        try fixture.append(try CopilotFixtures.permissionRequested("p1", id: "evt-duplicate") + "\n", to: url)
        fixture.clock.advance(by: TailerDefaults.permissionCandidateGraceSeconds + 0.5)
        await tailer.refresh()
        let afterDuplicate = await recorder.wait(forCount: waitingEvents + 1, timeout: .milliseconds(120))
        #expect(afterDuplicate.count == waitingEvents)

        try fixture.append(try CopilotFixtures.usageRecord() + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: waitingEvents + 2)
        let afterUsage = recorder.recordedEvents()
        #expect(turns(in: afterUsage).count == 1)
        #expect(statusActivities(in: afterUsage).last == .waitingForYou)

        try fixture.append(
            try CopilotFixtures.permissionCompleted("p1", timestamp: CopilotFixtures.fifthTimestamp) + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: waitingEvents + 3)
        #expect(statusActivities(in: recorder.recordedEvents()).last == .working)
        await tailer.shutdown()
    }
}
