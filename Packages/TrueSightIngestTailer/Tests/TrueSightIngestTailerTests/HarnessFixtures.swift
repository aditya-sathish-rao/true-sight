import Foundation

enum OpenCodeFixtures {
    static let sessionID = "ses_123"
    static let workspace = "/example/project"
    static let model = "example-model"
    static let referenceDate = Date(timeIntervalSince1970: 1_797_843_600)

    // swiftlint:disable line_length
    /// The shared OpenCode V2 plugin fixture from the fleet implementation plan, verbatim.
    static let fixture = """
        {"version":1,"id":"e1","sessionID":"ses_123","timestamp":"2026-12-21T09:00:00.000Z","type":"working","workspace":"/example/project","model":"example-model"}
        {"version":1,"id":"e2","sessionID":"ses_123","timestamp":"2026-12-21T09:00:01.000Z","type":"permission.asked","workspace":"/example/project","requestID":"p1"}
        {"version":1,"id":"e3","sessionID":"ses_123","timestamp":"2026-12-21T09:00:03.000Z","type":"permission.replied","workspace":"/example/project","requestID":"p1"}
        {"version":1,"id":"e4","sessionID":"ses_123","timestamp":"2026-12-21T09:00:04.000Z","type":"usage","workspace":"/example/project","model":"example-model","inputTokens":1200,"outputTokens":340,"cacheReadTokens":800}
        {"version":1,"id":"e5","sessionID":"ses_123","timestamp":"2026-12-21T09:00:05.000Z","type":"idle","workspace":"/example/project"}
        """
    // swiftlint:enable line_length

    static var lines: [String] {
        fixture.split(separator: "\n").map(String.init)
    }
}

enum CopilotFixtures {
    static let sessionID = "copilot-session-1"
    static let workspace = "/example/project"
    static let model = "gpt-5"
    static let version = "0.0.1"

    static let firstTimestamp = "2026-12-21T09:00:00.000Z"
    static let secondTimestamp = "2026-12-21T09:00:01.000Z"
    static let thirdTimestamp = "2026-12-21T09:00:03.000Z"
    static let fourthTimestamp = "2026-12-21T09:00:04.000Z"
    static let fifthTimestamp = "2026-12-21T09:00:05.000Z"

    static func line(_ record: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    static func event(
        id: String,
        type: String,
        timestamp: String = firstTimestamp,
        data: [String: Any] = [:]
    ) throws -> String {
        try line(["id": id, "type": type, "timestamp": timestamp, "data": data])
    }

    static func sessionStart(
        timestamp: String = firstTimestamp,
        cwd: String = workspace,
        model: String = CopilotFixtures.model
    ) throws -> String {
        try event(
            id: "evt-session",
            type: "session.start",
            timestamp: timestamp,
            data: [
                "context": ["cwd": cwd],
                "selectedModel": model,
                "copilotVersion": version,
            ]
        )
    }

    static func turnStart(
        id: String = "evt-turn-start",
        timestamp: String = firstTimestamp,
        parentToolCallId: String? = nil
    ) throws -> String {
        var data: [String: Any] = [:]
        if let parentToolCallId { data["parentToolCallId"] = parentToolCallId }
        return try event(id: id, type: "assistant.turn_start", timestamp: timestamp, data: data)
    }

    static func turnEnd(
        id: String = "evt-turn-end",
        timestamp: String = fifthTimestamp,
        parentToolCallId: String? = nil
    ) throws -> String {
        var data: [String: Any] = [:]
        if let parentToolCallId { data["parentToolCallId"] = parentToolCallId }
        return try event(id: id, type: "assistant.turn_end", timestamp: timestamp, data: data)
    }

    static func permissionRequested(
        _ requestID: String = "p1",
        id: String = "evt-permission-requested",
        timestamp: String = secondTimestamp
    ) throws -> String {
        try event(
            id: id,
            type: "permission.requested",
            timestamp: timestamp,
            data: ["requestId": requestID]
        )
    }

    static func permissionCompleted(
        _ requestID: String = "p1",
        id: String = "evt-permission-completed",
        timestamp: String = thirdTimestamp
    ) throws -> String {
        try event(
            id: id,
            type: "permission.completed",
            timestamp: timestamp,
            data: ["requestId": requestID]
        )
    }

    static func humanResponse(
        _ requestID: String = "p1",
        id: String = "evt-human-response",
        timestamp: String = thirdTimestamp
    ) throws -> String {
        try event(
            id: id,
            type: "human_response.recorded",
            timestamp: timestamp,
            data: ["requestId": requestID]
        )
    }

    static func toolStart(
        id: String = "evt-tool-start",
        timestamp: String = secondTimestamp,
        parentToolCallId: String? = nil
    ) throws -> String {
        var data: [String: Any] = ["toolCallId": "tool-1"]
        if let parentToolCallId { data["parentToolCallId"] = parentToolCallId }
        return try event(id: id, type: "tool.execution_start", timestamp: timestamp, data: data)
    }

    static func toolComplete(
        id: String = "evt-tool-complete",
        timestamp: String = thirdTimestamp,
        parentToolCallId: String? = nil
    ) throws -> String {
        var data: [String: Any] = ["toolCallId": "tool-1"]
        if let parentToolCallId { data["parentToolCallId"] = parentToolCallId }
        return try event(id: id, type: "tool.execution_complete", timestamp: timestamp, data: data)
    }

    static func usageRecord(
        id: String = "evt-usage",
        timestamp: String = fourthTimestamp,
        model: String = CopilotFixtures.model,
        apiCallId: String = "call-1",
        input: Int = 1_200,
        output: Int = 340,
        cacheRead: Int = 800,
        cacheWrite: Int = 0
    ) throws -> String {
        try event(
            id: id,
            type: "session.usage_record",
            timestamp: timestamp,
            data: [
                "usage": [
                    "model": model,
                    "apiCallId": apiCallId,
                    "inputTokens": input,
                    "outputTokens": output,
                    "cacheReadTokens": cacheRead,
                    "cacheWriteTokens": cacheWrite,
                ]
            ]
        )
    }

    static func fixture() throws -> String {
        try [
            sessionStart(),
            turnStart(),
            permissionRequested(),
            permissionCompleted(),
            turnEnd(),
        ].joined(separator: "\n")
    }
}
