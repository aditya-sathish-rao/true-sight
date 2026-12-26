import Foundation
import TrueSightCore

/// Tails GitHub Copilot CLI session event logs under `~/.copilot/session-state/<id>/events.jsonl`.
struct CopilotCLIAdapter: TranscriptSourceAdapter {
    static let provider = "copilot"

    static let capabilities = SourceCapabilities(
        transport: .appendOnlyJSONLFile,
        checkpoint: .byteOffset,
        providesUsage: true,
        // Copilot credits are not direct model API dollars, so the cost stays unavailable.
        providesCost: false,
        providesCompactionMarkers: false,
        providesParentSessionLink: false
    )

    let root: URL
    let now: @Sendable () -> Date

    var info: TranscriptSourceInfo {
        TranscriptSourceInfo(
            kind: .copilotCLI,
            provider: Self.provider,
            displayName: "Copilot CLI",
            root: root,
            capabilities: Self.capabilities
        )
    }

    func discover(now: Date) -> [SourceFile] {
        SourceScanner(
            root: root,
            now: self.now,
            identity: { url, _ in
                SourceIdentity(
                    sessionID: url.deletingLastPathComponent().lastPathComponent,
                    parentSessionID: nil
                )
            }
        )
        .discover()
        .filter { file in
            file.url.lastPathComponent == "events.jsonl"
                && file.url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL
                    == root.standardizedFileURL
        }
    }

    func makeReader() -> any TranscriptFileReader {
        CopilotCLIReader()
    }
}

/// Metadata and numbers from one Copilot CLI event line. Content-bearing fields are not declared.
private struct CopilotEvent: Decodable {
    let id: String?
    let type: String
    let timestamp: String?
    let agentId: String?
    let data: Payload?

    struct Payload: Decodable {
        let sessionId: String?
        let context: Context?
        let cwd: String?
        let selectedModel: String?
        let newModel: String?
        let model: String?
        let copilotVersion: String?
        let requestId: String?
        let toolCallId: String?
        let shutdownType: String?
        let usage: Usage?
    }

    struct Context: Decodable {
        let cwd: String?
    }

    struct Usage: Decodable {
        let model: String?
        let inputTokens: Int?
        let outputTokens: Int?
        let cacheReadTokens: Int?
        let cacheWriteTokens: Int?
        let apiCallId: String?
        let maxPromptTokens: Int?
    }
}

struct CopilotCLIReader: TranscriptFileReader {
    private var model: String?
    private var workspace: String?
    private var harnessVersion: String?
    private var expectedSessionID: String?

    mutating func begin(sessionID: String) {
        expectedSessionID = sessionID
    }

    mutating func prepareForResume(from url: URL, offset: UInt64) {
        var foundWorkspace: String?
        var foundModel: String?
        var foundVersion: String?
        scanLinesBackward(from: url, before: offset) { line in
            guard let event = try? JSONDecoder().decode(CopilotEvent.self, from: line),
                sessionIDMatches(event)
            else {
                return false
            }
            let metadata = Self.resumeMetadata(from: event)
            if foundWorkspace == nil { foundWorkspace = metadata.workspace }
            if foundModel == nil { foundModel = metadata.model }
            if foundVersion == nil { foundVersion = metadata.version }
            return foundWorkspace != nil && foundModel != nil && foundVersion != nil
        }
        if let foundWorkspace { workspace = foundWorkspace }
        if let foundModel { model = foundModel }
        if let foundVersion { harnessVersion = foundVersion }
    }

    private struct ResumeMetadata {
        var workspace: String?
        var model: String?
        var version: String?
    }

    private static func resumeMetadata(from event: CopilotEvent) -> ResumeMetadata {
        switch event.type {
        case "session.start", "session.resume":
            return ResumeMetadata(
                workspace: event.data?.context?.cwd ?? event.data?.cwd,
                model: event.data?.selectedModel ?? event.data?.model,
                version: event.data?.copilotVersion
            )
        case "session.context_changed":
            return ResumeMetadata(workspace: event.data?.cwd)
        case "session.model_change":
            return ResumeMetadata(model: event.data?.newModel)
        default:
            return ResumeMetadata()
        }
    }

    mutating func ingest(line: Data, at date: Date) -> SourceEntry {
        guard let event = try? JSONDecoder().decode(CopilotEvent.self, from: line) else {
            return SourceEntry()
        }
        let timestamp = event.timestamp.flatMap(TranscriptTimestamp.parse) ?? date
        return entry(for: event, at: timestamp)
    }

    private mutating func entry(for event: CopilotEvent, at timestamp: Date) -> SourceEntry {
        if let metadata = metadataEntry(for: event) {
            return metadata
        }
        switch event.type {
        case "user.message", "assistant.turn_start", "assistant.message",
            "tool.execution_start", "tool.execution_complete":
            return activityEntry(event, at: timestamp)
        case "permission.requested":
            return permissionRequestEntry(event, at: timestamp)
        case "permission.completed", "human_response.recorded":
            return permissionResolutionEntry(event, at: timestamp)
        case "session.usage_record":
            return usageEntry(from: event, at: timestamp)
        case "assistant.turn_end":
            return turnEndEntry(event, at: timestamp)
        case "session.error":
            return outcomeEntry(.failed, at: timestamp)
        case "abort":
            return outcomeEntry(.cancelled, at: timestamp)
        case "session.shutdown":
            return SourceEntry(projectPath: workspace).reporting(.idle, at: timestamp, model: model)
        default:
            return SourceEntry()
        }
    }

    private mutating func metadataEntry(for event: CopilotEvent) -> SourceEntry? {
        switch event.type {
        case "session.start", "session.resume":
            return startEntry(event)
        case "session.context_changed":
            return contextEntry(event)
        case "session.model_change":
            return modelChangeEntry(event)
        default:
            return nil
        }
    }

    private func sessionIDMatches(_ event: CopilotEvent) -> Bool {
        guard let sessionID = event.data?.sessionId, !sessionID.isEmpty,
            let expectedSessionID
        else { return true }
        return sessionID == expectedSessionID
    }

    private mutating func startEntry(_ event: CopilotEvent) -> SourceEntry {
        guard sessionIDMatches(event) else { return SourceEntry() }
        if let cwd = event.data?.context?.cwd ?? event.data?.cwd, !cwd.isEmpty {
            workspace = cwd
        }
        if let selected = event.data?.selectedModel ?? event.data?.model, !selected.isEmpty {
            model = selected
        }
        if let version = event.data?.copilotVersion, !version.isEmpty {
            harnessVersion = version
        }
        return SourceEntry(projectPath: workspace, harnessVersion: harnessVersion)
    }

    private mutating func contextEntry(_ event: CopilotEvent) -> SourceEntry {
        if let cwd = event.data?.cwd, !cwd.isEmpty {
            workspace = cwd
        }
        return SourceEntry(projectPath: workspace)
    }

    private mutating func modelChangeEntry(_ event: CopilotEvent) -> SourceEntry {
        if let next = event.data?.newModel, !next.isEmpty {
            model = next
        }
        return SourceEntry()
    }

    private mutating func activityEntry(_ event: CopilotEvent, at timestamp: Date) -> SourceEntry {
        if let named = event.data?.model, !named.isEmpty {
            model = named
        }
        return SourceEntry(projectPath: workspace).reporting(.started, at: timestamp, model: model)
    }

    private func permissionRequestEntry(_ event: CopilotEvent, at timestamp: Date) -> SourceEntry {
        guard let id = event.data?.requestId ?? event.data?.toolCallId, !id.isEmpty else {
            return SourceEntry()
        }
        return SourceEntry(projectPath: workspace).reporting(
            .permissionRequested(id, requiresConfirmation: true),
            at: timestamp,
            model: model
        )
    }

    private func permissionResolutionEntry(_ event: CopilotEvent, at timestamp: Date) -> SourceEntry {
        guard let id = event.data?.requestId, !id.isEmpty else {
            return SourceEntry()
        }
        return SourceEntry(projectPath: workspace).reporting(
            .permissionResolved(id),
            at: timestamp,
            model: model
        )
    }

    private mutating func turnEndEntry(_ event: CopilotEvent, at timestamp: Date) -> SourceEntry {
        // Nested agent turn endings do not finish the top-level session.
        guard event.agentId == nil else { return SourceEntry() }
        return SourceEntry(projectPath: workspace).reporting(.idle, at: timestamp, model: model)
    }

    private func outcomeEntry(_ kind: RunOutcome.Kind, at timestamp: Date) -> SourceEntry {
        SourceEntry(projectPath: workspace, outcome: SourceOutcome(kind: kind, occurredAt: timestamp))
    }

    private mutating func usageEntry(from event: CopilotEvent, at timestamp: Date) -> SourceEntry {
        guard let usage = event.data?.usage,
            usage.inputTokens != nil || usage.outputTokens != nil
        else {
            return SourceEntry(projectPath: workspace)
        }
        let namedModel = usage.model ?? event.data?.model ?? model
        guard let modelName = namedModel, !modelName.isEmpty else {
            return SourceEntry(projectPath: workspace)
        }
        model = modelName
        let rawInput = max(usage.inputTokens ?? 0, 0)
        let cacheRead = min(max(usage.cacheReadTokens ?? 0, 0), rawInput)
        let inputTokens = rawInput - cacheRead
        let outputTokens = max(usage.outputTokens ?? 0, 0)
        return SourceEntry(
            projectPath: workspace,
            provider: CopilotCLIAdapter.provider,
            turn: SourceTurn(
                model: modelName,
                inputTokens: inputTokens,
                outputTokens: outputTokens,
                cacheHitTokens: cacheRead,
                currentContextTokens: rawInput,
                occurredAt: timestamp,
                cost: .unavailable,
                eventID: usage.apiCallId ?? event.id,
                maxContextWindow: usage.maxPromptTokens
            )
        )
    }
}
