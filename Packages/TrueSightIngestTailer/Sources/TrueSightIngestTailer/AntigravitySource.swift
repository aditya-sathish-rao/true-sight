import Foundation
import TrueSightCore

/// Tails Antigravity transcripts at `<root>/<conversation-id>/.system_generated/logs/transcript.jsonl`.
struct AntigravityAdapter: TranscriptSourceAdapter {
    static let provider = "google"

    static let capabilities = SourceCapabilities(
        transport: .appendOnlyJSONLFile,
        checkpoint: .byteOffset,
        providesUsage: true,
        // Antigravity records token counts without a billed amount; turns are priced locally.
        providesCost: false,
        providesCompactionMarkers: false,
        providesParentSessionLink: false
    )

    let root: URL
    let pricing: PricingTable
    let now: @Sendable () -> Date

    var info: TranscriptSourceInfo {
        TranscriptSourceInfo(
            kind: .antigravity,
            provider: Self.provider,
            displayName: "Antigravity",
            root: root,
            capabilities: Self.capabilities
        )
    }

    /// Lists immediate `<conversation-id>` subdirectories and checks
    /// `.system_generated/logs/transcript.jsonl` directly, bypassing `SourceScanner`'s
    /// hidden-directory filter and avoiding scanning artifact directories.
    func discover(now: Date) -> [SourceFile] {
        guard
            let entries = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        else { return [] }

        var found: [SourceFile] = []
        for directory in entries {
            let isDirectory = (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDirectory else { continue }

            let transcriptURL =
                directory
                .appending(path: ".system_generated", directoryHint: .isDirectory)
                .appending(path: "logs", directoryHint: .isDirectory)
                .appending(path: "transcript.jsonl", directoryHint: .notDirectory)

            guard
                let attributes = try? FileManager.default.attributesOfItem(atPath: transcriptURL.path),
                let size = (attributes[.size] as? NSNumber)?.uint64Value
            else { continue }

            found.append(
                SourceFile(
                    url: transcriptURL,
                    path: transcriptURL.path,
                    sessionID: directory.lastPathComponent,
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
        AntigravityReader(pricing: pricing)
    }
}

/// One Antigravity transcript line at a time.
struct AntigravityReader: TranscriptFileReader {
    let pricing: PricingTable

    mutating func ingest(line: Data, at date: Date) -> SourceEntry {
        guard let record = try? JSONDecoder().decode(AntigravityRecord.self, from: line) else {
            return SourceEntry()
        }
        let occurredAt = record.createdAt.flatMap(TranscriptTimestamp.parse)
        let marker: ActivityMarker?
        if record.type == "USER_INPUT", record.source == "USER_EXPLICIT" {
            marker = .progress
        } else if record.type == "GENERIC", record.source == "MODEL", record.status == "DONE" {
            marker = .result(nil)
        } else if record.asksQuestion {
            // A generic result cannot identify which of several parallel tools returned.
            marker = record.toolCalls?.count == 1 ? .question(nil) : .concurrentQuestion
        } else {
            marker = nil
        }
        return entry(for: record, at: occurredAt).reporting(marker, at: occurredAt, model: record.model)
    }

    private func entry(for record: AntigravityRecord, at occurredAt: Date?) -> SourceEntry {
        let outcome = hostOutcome(for: record, occurredAt: occurredAt)
        guard
            record.source == "MODEL",
            let model = record.model,
            !model.isEmpty
        else {
            return SourceEntry(projectPath: "Antigravity", outcome: outcome)
        }

        let inputTokens = record.inputTokens ?? 0
        let outputTokens = record.outputTokens ?? 0
        let cacheReadTokens = record.cacheReadTokens ?? 0
        guard inputTokens > 0 || outputTokens > 0 || cacheReadTokens > 0 else {
            return SourceEntry(projectPath: "Antigravity", outcome: outcome)
        }

        let provider = model.lowercased().hasPrefix("claude") ? "anthropic" : AntigravityAdapter.provider
        let cost =
            pricing.estimatedCostUSD(
                forModel: model,
                inputTokens: inputTokens,
                outputTokens: outputTokens,
                cacheHitTokens: cacheReadTokens
            ).map(TurnCost.locallyEstimated) ?? .unavailable

        let awaitsUser =
            record.type == "PLANNER_RESPONSE"
            && record.status == "DONE"
            && (record.toolCalls?.isEmpty ?? true)

        return SourceEntry(
            projectPath: "Antigravity",
            provider: provider,
            turn: SourceTurn(
                model: model,
                inputTokens: inputTokens,
                outputTokens: outputTokens,
                cacheHitTokens: cacheReadTokens,
                currentContextTokens: inputTokens + cacheReadTokens,
                occurredAt: occurredAt,
                cost: cost,
                eventID: record.stepIndex.map { "step-\($0)" },
                awaitsUser: awaitsUser
            ),
            outcome: outcome
        )
    }
}

extension AntigravityReader {
    private func hostOutcome(for record: AntigravityRecord, occurredAt: Date?) -> SourceOutcome? {
        guard record.source == "MODEL", record.type == "PLANNER_RESPONSE" else { return nil }
        switch record.status {
        case "ERROR": return SourceOutcome(kind: .failed, occurredAt: occurredAt)
        case "CANCELED", "CANCELLED": return SourceOutcome(kind: .cancelled, occurredAt: occurredAt)
        default: return nil
        }
    }
}

private struct ToolCall: Decodable {
    let name: String?
}

/// The part of one Antigravity transcript line the tailer reads.
///
/// Only metadata and token counts are declared; `content`, `thinking`, and tool arguments are
/// never decoded, stored, logged, or published.
struct AntigravityRecord: Decodable {
    let stepIndex: Int?
    let source: String?
    let type: String?
    let status: String?
    let createdAt: String?
    let model: String?
    let inputTokens: Int?
    let cacheReadTokens: Int?
    let outputTokens: Int?
    fileprivate let toolCalls: [ToolCall]?

    var asksQuestion: Bool {
        source == "MODEL" && type == "PLANNER_RESPONSE" && status == "DONE"
            && toolCalls?.contains(where: { ToolBlocks.isQuestion($0.name) }) == true
    }

    enum CodingKeys: String, CodingKey {
        case stepIndex = "step_index"
        case source
        case type
        case status
        case createdAt = "created_at"
        case model
        case inputTokens = "input_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case outputTokens = "output_tokens"
        case toolCalls = "tool_calls"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stepIndex = try? container.decodeIfPresent(Int.self, forKey: .stepIndex)
        source = try? container.decodeIfPresent(String.self, forKey: .source)
        type = try? container.decodeIfPresent(String.self, forKey: .type)
        status = try? container.decodeIfPresent(String.self, forKey: .status)
        createdAt = try? container.decodeIfPresent(String.self, forKey: .createdAt)
        model = try? container.decodeIfPresent(String.self, forKey: .model)
        inputTokens = TokenCount.int(in: container, forKey: .inputTokens)
        cacheReadTokens = TokenCount.int(in: container, forKey: .cacheReadTokens)
        outputTokens = TokenCount.int(in: container, forKey: .outputTokens)
        toolCalls = try? container.decodeIfPresent([ToolCall].self, forKey: .toolCalls)
    }
}
