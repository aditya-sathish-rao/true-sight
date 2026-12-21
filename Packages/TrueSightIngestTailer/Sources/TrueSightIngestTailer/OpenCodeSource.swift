import Foundation
import TrueSightCore

/// Tails the OpenCode plugin's per-session JSONL files under the configured root.
struct OpenCodeAdapter: TranscriptSourceAdapter {
    static let provider = ""

    static let capabilities = SourceCapabilities(
        transport: .appendOnlyJSONLFile,
        checkpoint: .byteOffset,
        providesUsage: true,
        // The plugin writes token counts, not billed USD.
        providesCost: false,
        providesCompactionMarkers: false,
        providesParentSessionLink: false
    )

    let root: URL
    let now: @Sendable () -> Date

    var info: TranscriptSourceInfo {
        TranscriptSourceInfo(
            kind: .opencode,
            provider: Self.provider,
            displayName: "OpenCode",
            root: root,
            capabilities: Self.capabilities
        )
    }

    func discover(now: Date) -> [SourceFile] {
        guard
            let entries = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )
        else { return [] }

        var found: [SourceFile] = []
        for url in entries where url.pathExtension == TailerDefaults.transcriptExtension {
            guard
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                let size = (attributes[.size] as? NSNumber)?.uint64Value
            else { continue }
            let sessionID = url.deletingPathExtension().lastPathComponent
            guard !sessionID.isEmpty else { continue }
            found.append(
                SourceFile(
                    url: url,
                    path: url.path,
                    sessionID: sessionID,
                    parentSessionID: nil,
                    modificationDate: (attributes[.modificationDate] as? Date) ?? now,
                    size: size,
                    fileNumber: (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
                )
            )
        }
        return found.sorted { $0.path < $1.path }
    }

    func makeReader(sessionID: String) -> any TranscriptFileReader {
        OpenCodeReader(sessionID: sessionID)
    }
}

/// One OpenCode plugin record at a time.
struct OpenCodeReader: TranscriptFileReader {
    let sessionID: String
    private var workspace: String?
    private var model: String?
    private var resuming = false

    mutating func prepareForResume(from url: URL, offset: UInt64) -> SourceEntry {
        var resumedWorkspace: String?
        var resumedModel: String?
        scanLinesBackward(from: url, before: offset) { line in
            guard let record = try? JSONDecoder().decode(OpenCodeRecord.self, from: line),
                record.version == 1,
                !record.id.isEmpty,
                record.sessionID == sessionID,
                TranscriptTimestamp.parse(record.timestamp) != nil
            else { return false }
            if resumedWorkspace == nil, let value = record.workspace, !value.isEmpty {
                resumedWorkspace = value
            }
            if resumedModel == nil, let value = record.model, !value.isEmpty {
                resumedModel = value
            }
            return resumedWorkspace != nil && resumedModel != nil
        }
        if let resumedWorkspace { workspace = resumedWorkspace }
        if let resumedModel { model = resumedModel }
        resuming = resumedWorkspace != nil || resumedModel != nil
        return SourceEntry(projectPath: workspace, modelName: model)
    }

    mutating func ingest(line: Data, at date: Date) -> SourceEntry {
        let preservingRecovered = resuming
        resuming = false
        guard let record = try? JSONDecoder().decode(OpenCodeRecord.self, from: line),
            record.version == 1,
            !record.id.isEmpty,
            record.sessionID == sessionID,
            let occurredAt = TranscriptTimestamp.parse(record.timestamp)
        else { return SourceEntry() }
        if let value = record.workspace, !value.isEmpty,
            !preservingRecovered || workspace == nil
        {
            workspace = value
        }
        if let value = record.model, !value.isEmpty,
            !preservingRecovered || model == nil
        {
            model = value
        }
        let currentModel = model
        let entry = SourceEntry(projectPath: workspace, modelName: currentModel)
        if let marker = marker(for: record) {
            return entry.reporting(marker, at: occurredAt, model: currentModel)
        }
        if let turn = turn(from: record, at: occurredAt, model: currentModel) {
            return SourceEntry(projectPath: workspace, turn: turn, modelName: currentModel)
        }
        if let kind = outcomeKind(for: record.type) {
            return SourceEntry(
                projectPath: workspace,
                modelName: currentModel,
                outcome: SourceOutcome(kind: kind, occurredAt: occurredAt)
            )
        }
        return entry
    }

    private func marker(for record: OpenCodeRecord) -> ActivityMarker? {
        switch record.type {
        case "working": return .started
        case "idle": return .idle
        case "permission.asked":
            guard let id = record.requestID, !id.isEmpty else { return nil }
            return .permissionAsked(id)
        case "permission.replied":
            guard let id = record.requestID, !id.isEmpty else { return nil }
            return .permissionReplied(id)
        default: return nil
        }
    }

    private func outcomeKind(for type: String) -> RunOutcome.Kind? {
        switch type {
        case "failed": .failed
        case "cancelled": .cancelled
        default: nil
        }
    }

    private func turn(from record: OpenCodeRecord, at occurredAt: Date, model: String?) -> SourceTurn? {
        guard
            record.type == "usage",
            record.inputTokens != nil || record.outputTokens != nil || record.cacheReadTokens != nil,
            let model, !model.isEmpty
        else { return nil }
        let inputTokens = record.inputTokens ?? 0
        let outputTokens = record.outputTokens ?? 0
        let cacheReadTokens = record.cacheReadTokens ?? 0
        return SourceTurn(
            model: model,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheHitTokens: cacheReadTokens,
            currentContextTokens: inputTokens + cacheReadTokens,
            occurredAt: occurredAt,
            cost: .unavailable,
            eventID: record.id
        )
    }
}

private struct OpenCodeRecord: Decodable {
    let version: Int
    let id: String
    let sessionID: String
    let timestamp: String
    let type: String
    let workspace: String?
    let model: String?
    let requestID: String?
    let inputTokens: Int?
    let outputTokens: Int?
    let cacheReadTokens: Int?
}
