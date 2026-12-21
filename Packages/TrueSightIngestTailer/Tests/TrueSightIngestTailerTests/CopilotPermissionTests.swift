import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

@Suite("Copilot permission candidates")
struct CopilotPermissionTests {
    @Test func copilotAutomaticApprovalsNeverRaiseAWait() async throws {
        let fixture = try TailerFixture(clock: TestClock(start: OpenCodeFixtures.referenceDate))
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL()
        let tailer = makeCopilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())

        let sameBatch = try [
            CopilotFixtures.sessionStart(),
            CopilotFixtures.turnStart(),
            CopilotFixtures.permissionRequested("p1"),
            CopilotFixtures.permissionCompleted("p1"),
        ].joined(separator: "\n")
        try fixture.append(sameBatch + "\n", to: url)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        #expect(statusActivities(in: recorder.recordedEvents()) == [.working])

        let crossSweep = try [
            CopilotFixtures.permissionRequested("p2", id: "evt-request-2", timestamp: CopilotFixtures.secondTimestamp),
            CopilotFixtures.turnEnd(parentToolCallId: "nested"),
        ].joined(separator: "\n")
        try fixture.append(crossSweep + "\n", to: url)
        await tailer.refresh()
        fixture.clock.advance(by: TailerDefaults.permissionCandidateGraceSeconds + 0.5)

        try fixture.append(
            try CopilotFixtures.humanResponse("p2", id: "evt-response-2", timestamp: CopilotFixtures.thirdTimestamp)
                + "\n",
            to: url
        )
        await tailer.refresh()
        let afterApproval = await recorder.wait(forCount: 3, timeout: .milliseconds(150))
        #expect(statusActivities(in: afterApproval).allSatisfy { $0 != .waitingForYou })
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
