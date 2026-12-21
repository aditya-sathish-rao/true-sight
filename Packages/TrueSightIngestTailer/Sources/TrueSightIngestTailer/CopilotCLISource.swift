import Foundation
import TrueSightCore

/// Tails GitHub Copilot CLI session logs under `~/.copilot/session-state`.
struct CopilotCLIAdapter: TranscriptSourceAdapter {
    static let provider = ""

    static let capabilities = SourceCapabilities(
        transport: .appendOnlyJSONLFile,
        checkpoint: .byteOffset,
        providesUsage: true,
        // Copilot writes credits or token counts, not reliable USD cost.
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
            now: { now },
            identity: { url, _ in
                SourceIdentity(
                    sessionID: url.deletingLastPathComponent().lastPathComponent,
                    parentSessionID: nil
                )
            }
        ).discover().filter { file in
            file.url.lastPathComponent == "events.jsonl"
                && file.url.deletingLastPathComponent().deletingLastPathComponent()
                    .standardizedFileURL == root.standardizedFileURL
        }
    }

    func makeReader(sessionID: String) -> any TranscriptFileReader {
        CopilotCLIReader()
    }
}

/// One Copilot CLI event line at a time.
struct CopilotCLIReader: TranscriptFileReader {
    private var workspace: String?
    private var model: String?
    private var harnessVersion: String?
    private var resuming = false

    mutating func prepareForResume(from url: URL, offset: UInt64) -> SourceEntry {
        var resumedWorkspace: String?
        var resumedModel: String?
        var resumedVersion: String?
        scanLinesBackward(from: url, before: offset) { line in
            guard let event = try? JSONDecoder().decode(CopilotEvent.self, from: line) else {
                return false
            }
            let recovered = Self.recoveredResumeMetadata(from: event)
            if resumedWorkspace == nil { resumedWorkspace = recovered.workspace }
            if resumedModel == nil { resumedModel = recovered.model }
            if resumedVersion == nil { resumedVersion = recovered.version }
            return resumedWorkspace != nil && resumedModel != nil && resumedVersion != nil
        }
        if let resumedWorkspace { workspace = resumedWorkspace }
        if let resumedModel { model = resumedModel }
        if let resumedVersion { harnessVersion = resumedVersion }
        resuming = resumedWorkspace != nil || resumedModel != nil || resumedVersion != nil
        return SourceEntry(
            projectPath: workspace,
            harnessVersion: harnessVersion,
            modelName: model
        )
    }

    private struct ResumeMetadata {
        let workspace: String?
        let model: String?
        let version: String?
    }

    private static func recoveredResumeMetadata(from event: CopilotEvent) -> ResumeMetadata {
        let data = event.data
        switch event.type {
        case "session.start", "session.resume":
            return ResumeMetadata(
                workspace: nonEmpty(data?.cwdPath),
                model: nonEmpty(data?.selectedModelName),
                version: nonEmpty(data?.copilotVersion)
            )
        case "session.context_changed":
            return ResumeMetadata(
                workspace: nonEmpty(data?.cwdPath),
                model: nil,
                version: nil
            )
        case "session.model_change":
            return ResumeMetadata(
                workspace: nil,
                model: nonEmpty(data?.nextModelName),
                version: nil
            )
        default:
            return ResumeMetadata(workspace: nil, model: nil, version: nil)
        }
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    mutating func ingest(line: Data, at date: Date) -> SourceEntry {
        let preservingRecovered = resuming
        resuming = false
        guard let event = try? JSONDecoder().decode(CopilotEvent.self, from: line) else {
            return SourceEntry()
        }
        let occurredAt = event.timestamp.flatMap(TranscriptTimestamp.parse) ?? date
        if let metadata = applyMetadata(from: event, preservingRecovered: preservingRecovered) {
            return metadata
        }
        let entry = SourceEntry(projectPath: workspace)
        if let marker = marker(for: event) {
            return entry.reporting(marker, at: occurredAt, model: model)
        }
        guard event.type == "session.usage_record", let turn = turn(from: event, at: occurredAt) else {
            return entry
        }
        return SourceEntry(projectPath: workspace, turn: turn)
    }

    private mutating func applyMetadata(from event: CopilotEvent, preservingRecovered: Bool) -> SourceEntry? {
        switch event.type {
        case "session.start", "session.resume":
            Self.adopt(event.data?.cwdPath, into: &workspace, preservingRecovered: preservingRecovered)
            Self.adopt(event.data?.selectedModelName, into: &model, preservingRecovered: preservingRecovered)
            Self.adopt(
                event.data?.copilotVersion,
                into: &harnessVersion,
                preservingRecovered: preservingRecovered
            )
            return SourceEntry(projectPath: workspace, harnessVersion: harnessVersion, modelName: model)
        case "session.context_changed":
            Self.adopt(event.data?.cwdPath, into: &workspace, preservingRecovered: preservingRecovered)
            return SourceEntry(projectPath: workspace, modelName: model)
        case "session.model_change":
            Self.adopt(event.data?.nextModelName, into: &model, preservingRecovered: preservingRecovered)
            return SourceEntry(projectPath: workspace, modelName: model)
        default:
            return nil
        }
    }

    private static func adopt(_ value: String?, into field: inout String?, preservingRecovered: Bool) {
        guard let value, !value.isEmpty, !preservingRecovered || field == nil else { return }
        field = value
    }

    private func marker(for event: CopilotEvent) -> ActivityMarker? {
        switch event.type {
        case "user.message": return .started
        case "assistant.turn_start":
            return event.data?.parentToolCallId == nil ? .started : nil
        case "assistant.turn_end":
            return event.data?.parentToolCallId == nil ? .idle : nil
        case "tool.execution_start", "tool.execution_complete":
            return event.data?.parentToolCallId == nil ? .progress : nil
        default: return permissionMarker(for: event)
        }
    }

    private func permissionMarker(for event: CopilotEvent) -> ActivityMarker? {
        switch event.type {
        case "permission.requested":
            guard let id = event.data?.requestId, !id.isEmpty else { return nil }
            return .permissionAsked(id)
        case "permission.completed", "human_response.recorded":
            guard let id = event.data?.requestId, !id.isEmpty else { return nil }
            return .permissionReplied(id)
        default:
            return nil
        }
    }

    private func turn(from event: CopilotEvent, at occurredAt: Date) -> SourceTurn? {
        guard let usage = event.data?.usage else { return nil }
        let modelName = usage.model ?? model
        guard let modelName, !modelName.isEmpty else { return nil }
        let inputTokens = usage.inputTokens ?? 0
        let outputTokens = usage.outputTokens ?? 0
        let cacheReadTokens = usage.cacheReadTokens ?? 0
        let cacheWriteTokens = usage.cacheWriteTokens ?? 0
        guard inputTokens > 0 || outputTokens > 0 || cacheReadTokens > 0 || cacheWriteTokens > 0 else {
            return nil
        }
        return SourceTurn(
            model: modelName,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheHitTokens: cacheReadTokens,
            currentContextTokens: inputTokens + cacheReadTokens + cacheWriteTokens,
            occurredAt: occurredAt,
            cost: .unavailable,
            eventID: usage.apiCallId ?? event.id
        )
    }
}

/// The metadata-only part of one Copilot CLI JSONL event.
private struct CopilotEvent: Decodable {
    let id: String?
    let type: String
    let timestamp: String?
    let data: Payload?

    struct Payload: Decodable {
        let context: Context?
        let cwd, selectedModel, newModel, model, copilotVersion: String?
        let requestId, parentToolCallId, toolCallId: String?
        let usage: Usage?

        var cwdPath: String? { context?.cwd ?? cwd }
        var selectedModelName: String? { selectedModel ?? model }
        var nextModelName: String? { newModel ?? model ?? selectedModel }
    }

    struct Context: Decodable {
        let cwd: String?
    }

    struct Usage: Decodable {
        let model, apiCallId: String?
        let inputTokens, outputTokens, cacheReadTokens, cacheWriteTokens: Int?
    }
}
