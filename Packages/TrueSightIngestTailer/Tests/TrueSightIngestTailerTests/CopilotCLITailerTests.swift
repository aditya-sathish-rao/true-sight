import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

private enum CopilotFixtures {
    static let timestamp = "2026-12-21T09:00:00.000Z"

    static func stamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    static func line(
        _ type: String,
        id: String = "evt-1",
        timestamp: String = timestamp,
        agentId: String? = nil,
        data: [String: Any] = [:]
    ) throws -> String {
        var record: [String: Any] = [
            "id": id,
            "type": type,
            "timestamp": timestamp,
            "data": data,
        ]
        if let agentId { record["agentId"] = agentId }
        let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    static func start(
        sessionID: String = "session-1",
        cwd: String = "/Users/dev/copilot",
        model: String = "gpt-5-codex"
    ) throws -> String {
        try line(
            "session.start",
            data: [
                "sessionId": sessionID,
                "copilotVersion": "1.0.114",
                "selectedModel": model,
                "context": ["cwd": cwd],
            ]
        )
    }

    static func usage(
        id: String = "usage-1",
        apiCallID: String = "api-1",
        model: String = "gpt-5-codex",
        input: Int? = 100,
        output: Int? = 10,
        cacheRead: Int? = 20
    ) throws -> String {
        var usage: [String: Any] = ["model": model, "apiCallId": apiCallID, "maxPromptTokens": 272_000]
        if let input { usage["inputTokens"] = input }
        if let output { usage["outputTokens"] = output }
        if let cacheRead { usage["cacheReadTokens"] = cacheRead }
        return try line("session.usage_record", id: id, data: ["usage": usage])
    }
}

private func copilotStatuses(_ events: [TailerEvent], session: String) -> [TranscriptActivity] {
    events.compactMap { event in
        guard case .status(let id, let activity, _) = event, id == session else { return nil }
        return activity
    }
}

private func copilotTailer(_ fixture: TailerFixture) -> TranscriptTailer {
    TranscriptTailer(sources: [.copilotCLI(root: fixture.copilotRoot)], clock: { fixture.clock.now() })
}

struct CopilotCLITailerTests {
    @Test func discoversTwoSimultaneousWorkspacesWithDirectoryIdentity() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        try fixture.append(
            try CopilotFixtures.start(sessionID: "session-a", cwd: "/Users/dev/alpha") + "\n"
                + CopilotFixtures.line("user.message", id: "evt-a", data: ["turnId": "1"]) + "\n",
            to: fixture.copilotSessionURL(session: "session-a")
        )
        try fixture.append(
            try CopilotFixtures.start(sessionID: "session-b", cwd: "/Users/dev/beta") + "\n"
                + CopilotFixtures.line(
                    "user.message", id: "evt-b", timestamp: "2026-12-21T09:00:01.000Z", data: ["turnId": "1"]
                ) + "\n",
            to: fixture.copilotSessionURL(session: "session-b")
        )

        let tailer = copilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        let events = await recorder.wait(forCount: 4)
        let descriptors = appeared(in: events)
        #expect(Set(descriptors.map(\.id)) == ["session-a", "session-b"])
        #expect(descriptors.first { $0.id == "session-a" }?.projectPath == "/Users/dev/alpha")
        #expect(descriptors.first { $0.id == "session-b" }?.projectPath == "/Users/dev/beta")
        #expect(descriptors.first { $0.id == "session-a" }?.harness?.kind == .copilotCLI)
        await tailer.shutdown()
    }

    @Test func worksBeforeFirstTokenArrives() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        try fixture.append(
            try CopilotFixtures.start() + "\n"
                + CopilotFixtures.line("assistant.turn_start", id: "evt-start", data: ["turnId": "1"]) + "\n",
            to: fixture.copilotSessionURL(session: "session-1")
        )
        let tailer = copilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        let events = await recorder.wait(forCount: 2)
        let descriptor = try #require(appeared(in: events).first)
        #expect(descriptor.projectPath == "/Users/dev/copilot")
        #expect(descriptor.modelName == "gpt-5-codex")
        #expect(copilotStatuses(events, session: "session-1").last == .working)
        #expect(turns(in: events).isEmpty)
        await tailer.shutdown()
    }

    @Test func automaticPermissionApprovalNeverShowsWaiting() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL(session: "session-1")
        try fixture.append(
            try CopilotFixtures.start() + "\n"
                + CopilotFixtures.line("user.message", id: "evt-user", data: ["turnId": "1"]) + "\n"
                + CopilotFixtures.line(
                    "permission.requested", id: "evt-req", data: ["requestId": "req-1", "toolCallId": "call-1"]
                ) + "\n"
                + CopilotFixtures.line(
                    "permission.completed",
                    id: "evt-done",
                    data: ["requestId": "req-1", "decisionSource": "host_policy"]
                ) + "\n",
            to: url
        )
        let tailer = copilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        fixture.clock.advance(by: 3)
        await tailer.refresh()
        let statuses = copilotStatuses(recorder.recordedEvents(), session: "session-1")
        #expect(statuses.contains(.waitingForYou) == false)
        await tailer.shutdown()
    }

    @Test func unresolvedPermissionWaitsAndMatchingCompletionClearsIt() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL(session: "session-1")
        let now = fixture.clock.now()
        let stamp = CopilotFixtures.stamp(now)
        try fixture.append(
            try CopilotFixtures.start() + "\n"
                + CopilotFixtures.line(
                    "user.message", id: "evt-user", timestamp: stamp, data: ["turnId": "1"]
                ) + "\n"
                + CopilotFixtures.line(
                    "permission.requested", id: "evt-req", timestamp: stamp,
                    data: ["requestId": "req-1", "toolCallId": "call-1"]
                ) + "\n",
            to: url
        )
        let tailer = copilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        fixture.clock.advance(by: 3)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)
        #expect(copilotStatuses(recorder.recordedEvents(), session: "session-1").last == .waitingForYou)

        try fixture.append(
            try CopilotFixtures.line(
                "permission.completed",
                id: "evt-done",
                timestamp: CopilotFixtures.stamp(now.addingTimeInterval(4)),
                data: ["requestId": "req-1", "decisionSource": "human_response"]
            ) + "\n",
            to: url
        )
        await tailer.refresh()
        _ = await recorder.wait(forCount: 4)
        #expect(copilotStatuses(recorder.recordedEvents(), session: "session-1").last == .working)
        await tailer.shutdown()
    }

    @Test func unrelatedCompletionPreservesWaiting() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL(session: "session-1")
        let now = fixture.clock.now()
        let stamp = CopilotFixtures.stamp(now)
        try fixture.append(
            try CopilotFixtures.start() + "\n"
                + CopilotFixtures.line(
                    "user.message", id: "evt-user", timestamp: stamp, data: ["turnId": "1"]
                ) + "\n"
                + CopilotFixtures.line(
                    "permission.requested", id: "evt-req", timestamp: stamp,
                    data: ["requestId": "req-1", "toolCallId": "call-1"]
                ) + "\n",
            to: url
        )
        let tailer = copilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        fixture.clock.advance(by: 3)
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)

        try fixture.append(
            try CopilotFixtures.line(
                "permission.completed",
                id: "evt-other",
                timestamp: CopilotFixtures.stamp(now.addingTimeInterval(4)),
                data: ["requestId": "req-other", "decisionSource": "human_response"]
            ) + "\n",
            to: url
        )
        await tailer.refresh()
        let statuses = copilotStatuses(recorder.recordedEvents(), session: "session-1")
        #expect(statuses.last == .waitingForYou)
        await tailer.shutdown()
    }
}

extension CopilotCLITailerTests {
    @Test func duplicateUsageRecordsCountOnce() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let line = try CopilotFixtures.usage()
        try fixture.append(
            try CopilotFixtures.start() + "\n"
                + CopilotFixtures.line("user.message", id: "evt-user", data: ["turnId": "1"]) + "\n"
                + line + "\n" + line + "\n",
            to: fixture.copilotSessionURL(session: "session-1")
        )
        let tailer = copilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        let recorded = turns(in: recorder.recordedEvents())
        #expect(recorded.count == 1)
        #expect(recorded.first?.inputTokens == 80)
        #expect(recorded.first?.cacheHitTokens == 20)
        #expect(recorded.first?.currentContextTokens == 100)
        #expect(recorded.first?.maxContextWindow == 272_000)
        await tailer.shutdown()
    }

    @Test func nestedAgentTurnEndDoesNotEndParentActivity() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL(session: "session-1")
        try fixture.append(
            try CopilotFixtures.start() + "\n"
                + CopilotFixtures.line("user.message", id: "evt-user", data: ["turnId": "1"]) + "\n"
                + CopilotFixtures.line(
                    "assistant.turn_end", id: "evt-nested", agentId: "agent-1", data: ["turnId": "1"]
                ) + "\n",
            to: url
        )
        let tailer = copilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        #expect(copilotStatuses(recorder.recordedEvents(), session: "session-1").contains(.idle) == false)

        try fixture.append(
            try CopilotFixtures.line("assistant.turn_end", id: "evt-top", data: ["turnId": "1"]) + "\n",
            to: url
        )
        await tailer.refresh()
        _ = await recorder.wait(forCount: 3)
        #expect(copilotStatuses(recorder.recordedEvents(), session: "session-1").last == .idle)
        await tailer.shutdown()
    }

    @Test func checkpointResumeRestoresWorkspaceAndModel() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL(session: "session-1")
        try fixture.append(
            try CopilotFixtures.start(cwd: "/Users/dev/resumed", model: "initial") + "\n"
                + CopilotFixtures.line("session.model_change", id: "model", data: ["newModel": "gpt-5.1-codex"]) + "\n"
                + CopilotFixtures.line("user.message", id: "evt-user", data: ["turnId": "1"]) + "\n",
            to: url
        )
        let first = copilotTailer(fixture)
        let firstRecorder = EventRecorder(first.events())
        await first.refresh()
        _ = await firstRecorder.wait(forCount: 2)
        let checkpoints = await first.checkpoints()
        await first.shutdown()

        try fixture.append(
            try CopilotFixtures.line(
                "session.usage_record",
                id: "evt-usage",
                timestamp: "2026-12-21T09:00:05.000Z",
                data: ["usage": ["apiCallId": "api-2", "inputTokens": 50, "outputTokens": 5]]
            ) + "\n",
            to: url
        )
        let second = TranscriptTailer(
            sources: [.copilotCLI(root: fixture.copilotRoot)],
            checkpoints: checkpoints,
            clock: { fixture.clock.now() }
        )
        let secondRecorder = EventRecorder(second.events())
        await second.refresh()
        let events = await secondRecorder.wait(forCount: 2)
        let descriptor = try #require(appeared(in: events).last)
        #expect(descriptor.projectPath == "/Users/dev/resumed")
        #expect(descriptor.modelName == "gpt-5.1-codex")
        await second.shutdown()
    }

    @Test func partialAndMalformedLinesDoNotLoseFollowingEvents() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let url = fixture.copilotSessionURL(session: "session-1")
        let user = try CopilotFixtures.line("user.message", id: "evt-user", data: ["turnId": "1"])
        let split = user.index(user.startIndex, offsetBy: user.count / 2)
        try fixture.append(
            try CopilotFixtures.start() + "\n" + "not json\n" + String(user[..<split]),
            to: url
        )
        let tailer = copilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        let before = await recorder.wait(forCount: 1, timeout: .milliseconds(150))
        #expect(before.contains { if case .status = $0 { return true } else { return false } } == false)

        try fixture.append(String(user[split...]) + "\n", to: url)
        await tailer.refresh()
        let events = await recorder.wait(forCount: 2)
        #expect(copilotStatuses(events, session: "session-1").last == .working)
        await tailer.shutdown()
    }

    @Test func missingUsageAndUnknownEventsProduceNoTurns() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        try fixture.append(
            try CopilotFixtures.start() + "\n"
                + CopilotFixtures.line("user.message", id: "evt-user", data: ["turnId": "1"]) + "\n"
                + CopilotFixtures.line("unknown.event", id: "evt-unknown", data: [:]) + "\n"
                + CopilotFixtures.line(
                    "session.usage_record", id: "evt-empty", data: ["usage": ["model": "gpt-5-codex"]]
                ) + "\n",
            to: fixture.copilotSessionURL(session: "session-1")
        )
        let tailer = copilotTailer(fixture)
        let recorder = EventRecorder(tailer.events())
        await tailer.refresh()
        _ = await recorder.wait(forCount: 2)
        #expect(turns(in: recorder.recordedEvents()).isEmpty)
        await tailer.shutdown()
    }
}
