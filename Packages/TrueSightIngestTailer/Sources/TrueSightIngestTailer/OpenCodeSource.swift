import Foundation
import TrueSightCore

/// Tails metadata-only JSONL records written by the local OpenCode plugin.
struct OpenCodeAdapter: TranscriptSourceAdapter {
    static let provider = "opencode"

    static let capabilities = SourceCapabilities(
        transport: .appendOnlyJSONLFile,
        checkpoint: .byteOffset,
        providesUsage: true,
        // The plugin carries token counts only; it never invents a dollar cost.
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
        SourceScanner(
            root: root,
            now: self.now,
            identity: { url, _ in
                SourceIdentity(
                    sessionID: url.deletingPathExtension().lastPathComponent,
                    parentSessionID: nil
                )
            }
        )
        .discover()
        .filter { file in
            file.url.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL
        }
    }

    func makeReader() -> any TranscriptFileReader {
        OpenCodeReader()
    }
}

/// One metadata record from `~/Library/Application Support/True Sight/opencode/<session>.jsonl`.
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

struct OpenCodeReader: TranscriptFileReader {
    private var expectedSessionID: String?
    private var seenRecordIDs: Set<String> = []
    private var workspace: String?
    private var model: String?

    mutating func begin(sessionID: String) {
        expectedSessionID = sessionID
    }

    mutating func prepareForResume(from url: URL, offset: UInt64) {
        var foundWorkspace: String?
        var foundModel: String?
        scanLinesBackward(from: url, before: offset) { line in
            guard let record = try? JSONDecoder().decode(OpenCodeRecord.self, from: line),
                record.version == 1, record.sessionID == expectedSessionID,
                TranscriptTimestamp.parse(record.timestamp) != nil
            else {
                return false
            }
            if foundWorkspace == nil { foundWorkspace = record.workspace }
            if foundModel == nil { foundModel = record.model }
            return foundWorkspace != nil && foundModel != nil
        }
        if let foundWorkspace { workspace = foundWorkspace }
        if let foundModel { model = foundModel }
    }

    mutating func ingest(line: Data, at date: Date) -> SourceEntry {
        guard let record = try? JSONDecoder().decode(OpenCodeRecord.self, from: line),
            record.version == 1,
            let expectedSessionID,
            record.sessionID == expectedSessionID,
            let timestamp = TranscriptTimestamp.parse(record.timestamp),
            seenRecordIDs.insert(record.id).inserted
        else {
            return SourceEntry()
        }
        if let recordWorkspace = record.workspace, !recordWorkspace.isEmpty {
            workspace = recordWorkspace
        }
        if let recordModel = record.model, !recordModel.isEmpty {
            model = recordModel
        }
        return entry(for: record, at: timestamp)
    }

    private func entry(for record: OpenCodeRecord, at timestamp: Date) -> SourceEntry {
        let entry = SourceEntry(projectPath: workspace)
        let modelName = record.model ?? model
        switch record.type {
        case "working":
            return entry.reporting(.started, at: timestamp, model: modelName)
        case "idle":
            return entry.reporting(.idle, at: timestamp, model: modelName)
        case "permission.asked":
            return permissionEntry(record, at: timestamp, model: modelName, entry: entry)
        case "permission.replied":
            guard let id = record.requestID, !id.isEmpty else { return entry }
            return entry.reporting(.permissionResolved(id), at: timestamp, model: modelName)
        case "failed":
            return SourceEntry(projectPath: workspace, outcome: SourceOutcome(kind: .failed, occurredAt: timestamp))
        case "cancelled":
            return SourceEntry(projectPath: workspace, outcome: SourceOutcome(kind: .cancelled, occurredAt: timestamp))
        case "usage":
            return usageEntry(record, at: timestamp)
        default:
            return entry
        }
    }

    private func permissionEntry(
        _ record: OpenCodeRecord,
        at timestamp: Date,
        model: String?,
        entry: SourceEntry
    ) -> SourceEntry {
        guard let id = record.requestID, !id.isEmpty else { return entry }
        return entry.reporting(
            .permissionRequested(id, requiresConfirmation: false),
            at: timestamp,
            model: model
        )
    }

    private func usageEntry(_ record: OpenCodeRecord, at timestamp: Date) -> SourceEntry {
        guard record.inputTokens != nil || record.outputTokens != nil else {
            return SourceEntry(projectPath: workspace)
        }
        guard let modelName = record.model ?? model, !modelName.isEmpty else {
            return SourceEntry(projectPath: workspace)
        }
        let input = max(record.inputTokens ?? 0, 0)
        let output = max(record.outputTokens ?? 0, 0)
        let cache = max(record.cacheReadTokens ?? 0, 0)
        return SourceEntry(
            projectPath: workspace,
            provider: OpenCodeAdapter.provider,
            turn: SourceTurn(
                model: modelName,
                inputTokens: input,
                outputTokens: output,
                cacheHitTokens: cache,
                currentContextTokens: input + cache,
                occurredAt: timestamp,
                cost: .unavailable,
                eventID: record.id
            )
        )
    }
}
