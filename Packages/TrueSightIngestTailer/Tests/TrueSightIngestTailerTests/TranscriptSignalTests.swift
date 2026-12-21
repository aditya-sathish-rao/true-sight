import Foundation
import Testing
import TrueSightCore

@testable import TrueSightIngestTailer

struct TranscriptSignalTests {
    @Test func outcomesSurviveMissingUsage() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let antigravity = fixture.root.appending(path: "agy/.system_generated/logs/transcript.jsonl")
        try fixture.append(
            #"{"source":"MODEL","type":"PLANNER_RESPONSE","status":"CANCELED"}"# + "\n",
            to: antigravity
        )
        try fixture.append(
            #"{"type":"message","message":{"role":"assistant","stopReason":"error"}}"# + "\n",
            to: fixture.piSessionURL(session: "pi")
        )
        try fixture.append(
            #"{"type":"event_msg","payload":{"type":"task_complete"}}"# + "\n",
            to: fixture.codexSessionURL(session: "codex")
        )
        let tailer = TranscriptTailer(
            sources: [.antigravity(root: fixture.root), .pi(root: fixture.piRoot), .codex(root: fixture.codexRoot)],
            clock: { fixture.clock.now() }
        )
        let stream = tailer.events()
        await tailer.refresh()
        await tailer.shutdown()
        var results: [String: RunOutcome.Kind] = [:]
        for await event in stream {
            if case .runOutcome(let outcome) = event { results[outcome.sessionID] = outcome.kind }
        }
        #expect(results == ["agy": .cancelled, "pi": .failed, "codex": .succeeded])
    }
}

extension TranscriptSignalTests {
    @Test func questionsAndAnswersAcrossHarnesses() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let agy = fixture.root.appending(path: "agy/.system_generated/logs/transcript.jsonl")
        let piURL = fixture.piSessionURL(session: "pi")
        let claude = fixture.sessionURL(session: "claude")
        let codex = fixture.codexSessionURL(session: "codex")
        let tailer = TranscriptTailer(
            sources: [
                .antigravity(root: fixture.root), .pi(root: fixture.piRoot), .codex(root: fixture.codexRoot),
                .claudeCode(root: fixture.root),
            ],
            clock: { fixture.clock.now() }
        )
        let stream = tailer.events()
        try fixture.append(
            #"{"type":"message","message":{"role":"assistant","content":[{"type":"toolCall","name":"read"}]}}"#
                + "\n", to: piURL)
        try fixture.append(
            """
            {"type":"message","message":{"role":"assistant","model":"deepseek-flash",
            "content":[{"type":"toolCall","name":"ask_question","id":"p"}]}}
            """.replacingOccurrences(of: "\n", with: "") + "\n", to: piURL)
        try fixture.append(
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"AskUserQuestion","id":"a"}]}}"#
                + "\n", to: claude)
        try fixture.append(
            #"{"type":"response_item","payload":{"type":"function_call","name":"request_user_input","call_id":"c"}}"#
                + "\n", to: codex)
        try fixture.append(
            """
            {"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","model":"gemini",
            "input_tokens":2,"tool_calls":[{"name":"ask_question"}]}
            """.replacingOccurrences(of: "\n", with: "") + "\n", to: agy)
        await tailer.refresh()
        fixture.clock.advance(by: 1)
        try fixture.append(#"{"type":"message","message":{"role":"toolResult","toolCallId":"p"}}"# + "\n", to: piURL)
        try fixture.append(
            #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"a"}]}}"# + "\n", to: claude)
        try fixture.append(
            #"{"type":"response_item","payload":{"type":"function_call_output","call_id":"c"}}"# + "\n", to: codex)
        try fixture.append(#"{"type":"GENERIC","source":"MODEL","status":"DONE"}"# + "\n", to: agy)
        await tailer.refresh()
        await tailer.shutdown()
        var events: [TailerEvent] = []
        for await event in stream { events.append(event) }
        checkQuestionEvents(events)
    }

    private func checkQuestionEvents(_ events: [TailerEvent]) {
        for session in ["pi", "codex", "agy", "claude"] {
            let activity = events.compactMap { event -> TranscriptActivity? in
                guard case .status(let sessionID, let activity, _) = event, sessionID == session else { return nil }
                return activity
            }
            #expect(activity == [.waitingForYou, .working])
            #expect(appeared(in: events).contains { $0.id == session })
        }
        #expect(turns(in: events).count == 1)
    }
}

extension TranscriptSignalTests {
    @Test(arguments: ["other", "question"])
    func replayOnlyReportsUnresolvedQuestions(reply: String) async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let file = fixture.codexSessionURL(session: "thread")
        let content = """
            {"type":"response_item","payload":{"type":"function_call","name":"request_user_input","call_id":"question"}}
            {"type":"response_item","payload":{"type":"function_call_output","call_id":"\(reply)"}}
            """
        try fixture.append(content + "\n", to: file)
        let tailer = TranscriptTailer(sources: [.codex(root: fixture.codexRoot)], clock: { fixture.clock.now() })
        let stream = tailer.events()
        await tailer.refresh()
        await tailer.shutdown()
        var states: [TranscriptActivity] = []
        for await event in stream {
            if case .status(_, let activity, _) = event { states.append(activity) }
        }
        #expect(states == (reply == "question" ? [.working] : [.waitingForYou]))
    }

    @Test func claudeErrorFlagTakesPrecedenceOverSuccess() async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let file = fixture.sessionURL(session: "claude")
        try fixture.append(#"{"type":"result","subtype":"success","is_error":true}"# + "\n", to: file)
        let tailer = TranscriptTailer(sources: [.claudeCode(root: fixture.root)], clock: { fixture.clock.now() })
        let stream = tailer.events()
        await tailer.refresh()
        await tailer.shutdown()
        var results: [RunOutcome.Kind] = []
        for await event in stream {
            if case .runOutcome(let outcome) = event { results.append(outcome.kind) }
        }
        #expect(results == [.failed])
    }
}

extension TranscriptSignalTests {
    @Test(arguments: [true, false])
    func claudePermissionWaitClearsOnToolResult(stale: Bool) async throws {
        let fixture = try TailerFixture()
        defer { fixture.remove() }
        let file = fixture.sessionURL(session: "claude")
        let marker = file.appendingPathExtension("true-sight-wait")
        try fixture.append(
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash"}]}}"# + "\n",
            to: file)
        try Data().write(to: marker)
        let now = fixture.clock.now()
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-2)], ofItemAtPath: file.path)
        let date = now.addingTimeInterval(stale ? -3 : -1)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: marker.path)
        let tailer = TranscriptTailer(sources: [.claudeCode(root: fixture.root)], clock: { fixture.clock.now() })
        let stream = tailer.events()
        await tailer.refresh()
        await tailer.refresh()
        try fixture.append(
            #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"b"}]}}"# + "\n",
            to: file)
        await tailer.refresh()
        await tailer.shutdown()
        var states: [TranscriptActivity] = []
        for await event in stream {
            if case .status("claude", let activity, _) = event { states.append(activity) }
            if case .turnAppended = event { Issue.record("Permission events must not add usage") }
        }
        #expect(states == (stale ? [] : [.waitingForYou, .working]))
    }
}
