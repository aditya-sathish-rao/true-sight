import Foundation
import TrueSightCore

/// Tails OpenAI Codex CLI transcripts, one JSONL file per session.
struct CodexAdapter: TranscriptSourceAdapter {
    static let provider = "openai"

    static let capabilities = SourceCapabilities(
        transport: .appendOnlyJSONLFile,
        checkpoint: .byteOffset,
        providesUsage: true,
        // Codex transcripts record token counts, not billed USD. The turn cost is priced locally.
        providesCost: false,
        providesCompactionMarkers: false,
        providesParentSessionLink: false
    )

    let root: URL
    let pricing: PricingTable
    let now: @Sendable () -> Date

    var info: TranscriptSourceInfo {
        TranscriptSourceInfo(
            kind: .codex,
            provider: Self.provider,
            displayName: "Codex",
            root: root,
            capabilities: Self.capabilities
        )
    }

    func discover(now: Date) -> [SourceFile] {
        SourceScanner(root: root, now: self.now, identity: SourceLayout.codex).discover()
    }

    func makeReader(sessionID: String) -> any TranscriptFileReader {
        CodexReader(pricing: pricing)
    }
}

/// One Codex CLI transcript line at a time.
///
/// Codex writes `session_meta` and `turn_context` on separate lines from `token_count` events, so
/// the reader carries the working directory, CLI version, model, and previous cumulative token
/// snapshot across lines.
struct CodexReader: TranscriptFileReader {
    let pricing: PricingTable
    private var model: String?
    private var projectPath: String?
    private var harnessVersion: String?
    private var previousTotalUsage: CodexTokenUsage?
    private var lastContextTokens: Int = 0

    init(pricing: PricingTable) {
        self.pricing = pricing
    }

    mutating func prepareForResume(from url: URL, offset: UInt64) -> SourceEntry {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return SourceEntry() }
        defer { try? handle.close() }
        let resume = Self.resumeState(before: offset, in: handle)
        previousTotalUsage = resume.previousTotalUsage
        if let model = resume.model {
            self.model = model
        }
        if let lastContextTokens = resume.lastContextTokens {
            self.lastContextTokens = lastContextTokens
        }
        return SourceEntry()
    }

    mutating func ingest(line: Data, at date: Date) -> SourceEntry {
        guard let record = try? JSONDecoder().decode(CodexRecord.self, from: line) else {
            return SourceEntry()
        }
        switch record.type {
        case "session_meta":
            return sessionMeta(from: record)
        case "turn_context":
            if let nextModel = record.payload?.model, !nextModel.isEmpty {
                model = nextModel
            }
            return SourceEntry(projectPath: projectPath, harnessVersion: harnessVersion)
        case "response_item":
            let marker: ActivityMarker?
            switch record.payload?.type {
            case "function_call" where ToolBlocks.isQuestion(record.payload?.name):
                marker = .question(record.payload?.callID)
            case "function_call_output":
                marker = .result(record.payload?.callID)
            default: marker = nil
            }
            return SourceEntry().reporting(
                marker, at: record.timestamp.flatMap(TranscriptTimestamp.parse), model: model)
        case "event_msg":
            return eventMessage(from: record)
        default:
            return SourceEntry()
        }
    }

    private mutating func sessionMeta(from record: CodexRecord) -> SourceEntry {
        if let cwd = record.payload?.cwd, !cwd.isEmpty {
            projectPath = cwd
        }
        if let version = record.payload?.cliVersion, !version.isEmpty {
            harnessVersion = version
        }
        return SourceEntry(
            projectPath: projectPath,
            harnessVersion: harnessVersion,
            nativeSession: Self.nativeSession(from: record.payload)
        )
    }

    private mutating func eventMessage(from record: CodexRecord) -> SourceEntry {
        switch record.payload?.type {
        case "task_started":
            return SourceEntry().reporting(
                .progress, at: record.timestamp.flatMap(TranscriptTimestamp.parse), model: model)
        case "task_complete":
            return taskComplete(from: record)
        case "turn_aborted":
            return turnAborted(from: record)
        case "token_count":
            return turn(from: record)
        default:
            return SourceEntry()
        }
    }

    private mutating func turn(from record: CodexRecord) -> SourceEntry {
        guard let info = record.payload?.info, let modelName = model else {
            return SourceEntry()
        }

        // Codex sometimes emits duplicate `token_count` events with identical cumulative totals.
        if let totalUsage = info.totalTokenUsage, totalUsage == previousTotalUsage {
            return SourceEntry()
        }

        let turnUsage: CodexTokenUsage
        if let lastUsage = info.lastTokenUsage {
            turnUsage = lastUsage
        } else if let totalUsage = info.totalTokenUsage {
            turnUsage = totalUsage.delta(from: previousTotalUsage)
        } else {
            return SourceEntry()
        }

        if let totalUsage = info.totalTokenUsage {
            previousTotalUsage = totalUsage
        }

        let rawInputTokens = max(0, turnUsage.inputTokens)
        let cacheHitTokens = min(max(0, turnUsage.cachedInputTokens), rawInputTokens)
        let inputTokens = rawInputTokens - cacheHitTokens
        let outputTokens = max(0, turnUsage.outputTokens)
        let currentContextTokens = rawInputTokens
        lastContextTokens = currentContextTokens
        let cost =
            pricing.estimatedCostUSD(
                forModel: modelName,
                inputTokens: inputTokens,
                outputTokens: outputTokens,
                cacheHitTokens: cacheHitTokens
            ).map(TurnCost.locallyEstimated) ?? .unavailable

        return SourceEntry(
            projectPath: projectPath,
            provider: CodexAdapter.provider,
            turn: SourceTurn(
                model: modelName,
                inputTokens: inputTokens,
                outputTokens: outputTokens,
                cacheHitTokens: cacheHitTokens,
                currentContextTokens: currentContextTokens,
                occurredAt: record.timestamp.flatMap(TranscriptTimestamp.parse),
                cost: cost,
                maxContextWindow: info.modelContextWindow
            ),
            harnessVersion: harnessVersion,
            modelContextWindow: info.modelContextWindow
        )
    }

    private struct ResumeState {
        var previousTotalUsage: CodexTokenUsage?
        var model: String?
        var lastContextTokens: Int?
        var pendingContextTotal: CodexTokenUsage?
        var contextResolved = false
    }

    private static func resumeState(before offset: UInt64, in handle: FileHandle) -> ResumeState {
        var state = ResumeState()
        scanLinesBackward(in: handle, before: offset) { line in
            guard let record = try? JSONDecoder().decode(CodexRecord.self, from: Data(line)) else {
                return false
            }
            apply(record: record, to: &state)
            return state.previousTotalUsage != nil && state.model != nil && state.contextResolved
        }
        if !state.contextResolved, let pending = state.pendingContextTotal {
            state.lastContextTokens = max(0, pending.inputTokens)
        }
        return state
    }

    private static func apply(record: CodexRecord, to state: inout ResumeState) {
        if record.type == "turn_context" {
            applyModel(record, to: &state)
        } else if let info = tokenCountInfo(record) {
            applyTokenCount(info, to: &state)
        }
    }

    private static func applyModel(_ record: CodexRecord, to state: inout ResumeState) {
        guard state.model == nil, let name = record.payload?.model, !name.isEmpty else { return }
        state.model = name
    }

    private static func tokenCountInfo(_ record: CodexRecord) -> CodexTokenInfo? {
        guard record.type == "event_msg", record.payload?.type == "token_count" else { return nil }
        guard let info = record.payload?.info else { return nil }
        guard info.lastTokenUsage != nil || info.totalTokenUsage != nil else { return nil }
        return info
    }

    private static func applyTokenCount(_ info: CodexTokenInfo, to state: inout ResumeState) {
        if state.previousTotalUsage == nil, let total = info.totalTokenUsage {
            state.previousTotalUsage = total
        }
        if !state.contextResolved {
            updateContextTokens(from: info, in: &state)
        }
    }

    private static func updateContextTokens(from info: CodexTokenInfo, in state: inout ResumeState) {
        if let pending = state.pendingContextTotal {
            guard let older = info.totalTokenUsage else { return }
            state.lastContextTokens = max(0, pending.delta(from: older).inputTokens)
            state.contextResolved = true
            state.pendingContextTotal = nil
        } else if let last = info.lastTokenUsage {
            state.lastContextTokens = max(0, last.inputTokens)
            state.contextResolved = true
        } else if let total = info.totalTokenUsage {
            state.pendingContextTotal = total
        }
    }

    private func taskComplete(from record: CodexRecord) -> SourceEntry {
        let occurredAt = record.timestamp.flatMap(TranscriptTimestamp.parse)
        let outcome = SourceOutcome(kind: .succeeded, occurredAt: occurredAt)
        guard let modelName = model else { return SourceEntry(outcome: outcome) }
        return SourceEntry(
            projectPath: projectPath,
            provider: CodexAdapter.provider,
            turn: SourceTurn(
                model: modelName,
                inputTokens: 0,
                outputTokens: 0,
                cacheHitTokens: 0,
                currentContextTokens: lastContextTokens,
                occurredAt: occurredAt,
                cost: .unavailable,
                awaitsUser: false
            ),
            harnessVersion: harnessVersion,
            outcome: outcome
        )
    }

    private func turnAborted(from record: CodexRecord) -> SourceEntry {
        let reason = record.payload?.reason?.lowercased() ?? ""
        let kind: RunOutcome.Kind =
            reason.contains("interrupt") || reason.contains("cancel") ? .cancelled : .failed
        return SourceEntry(
            projectPath: projectPath,
            outcome: SourceOutcome(
                kind: kind,
                occurredAt: record.timestamp.flatMap(TranscriptTimestamp.parse)
            )
        )
    }

    private static func nativeSession(from payload: CodexPayload?) -> NativeSessionReference? {
        guard let id = payload?.id, !id.isEmpty else { return nil }
        let host: NativeSessionReference.Host =
            payload?.originator?.caseInsensitiveCompare("Codex Desktop") == .orderedSame
            ? .codexDesktop : .codexCLI
        return NativeSessionReference(host: host, kind: .id, value: id)
    }
}

/// The part of one Codex transcript line the tailer reads.
///
/// Only metadata and token counts are declared. Prompt, response, and tool-output text are never
/// decoded, stored, logged, or published.
struct CodexRecord: Decodable {
    let timestamp: String?
    let type: String?
    let payload: CodexPayload?
}

struct CodexPayload: Decodable {
    let name: String?
    let callID: String?
    let type: String?
    let id: String?
    let cwd: String?
    let cliVersion: String?
    let model: String?
    let info: CodexTokenInfo?
    let originator: String?
    let reason: String?

    enum CodingKeys: String, CodingKey {
        case type
        case id
        case cwd
        case name
        case callID = "call_id"
        case cliVersion = "cli_version"
        case model
        case info
        case originator
        case reason
    }
}

struct CodexTokenInfo: Decodable {
    let totalTokenUsage: CodexTokenUsage?
    let lastTokenUsage: CodexTokenUsage?
    let modelContextWindow: Int?

    enum CodingKeys: String, CodingKey {
        case totalTokenUsage = "total_token_usage"
        case lastTokenUsage = "last_token_usage"
        case modelContextWindow = "model_context_window"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        totalTokenUsage = try? container.decodeIfPresent(CodexTokenUsage.self, forKey: .totalTokenUsage)
        lastTokenUsage = try? container.decodeIfPresent(CodexTokenUsage.self, forKey: .lastTokenUsage)
        modelContextWindow = TokenCount.int(in: container, forKey: .modelContextWindow)
    }
}

struct CodexTokenUsage: Decodable, Equatable {
    let inputTokens: Int
    let cachedInputTokens: Int
    let outputTokens: Int
    let reasoningOutputTokens: Int

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case cachedInputTokens = "cached_input_tokens"
        case outputTokens = "output_tokens"
        case reasoningOutputTokens = "reasoning_output_tokens"
    }

    init(
        inputTokens: Int,
        cachedInputTokens: Int,
        outputTokens: Int,
        reasoningOutputTokens: Int
    ) {
        self.inputTokens = inputTokens
        self.cachedInputTokens = cachedInputTokens
        self.outputTokens = outputTokens
        self.reasoningOutputTokens = reasoningOutputTokens
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        inputTokens = TokenCount.int(in: container, forKey: .inputTokens) ?? 0
        cachedInputTokens = TokenCount.int(in: container, forKey: .cachedInputTokens) ?? 0
        outputTokens = TokenCount.int(in: container, forKey: .outputTokens) ?? 0
        reasoningOutputTokens = TokenCount.int(in: container, forKey: .reasoningOutputTokens) ?? 0
    }

    func delta(from previous: CodexTokenUsage?) -> CodexTokenUsage {
        CodexTokenUsage(
            inputTokens: max(0, inputTokens - (previous?.inputTokens ?? 0)),
            cachedInputTokens: max(0, cachedInputTokens - (previous?.cachedInputTokens ?? 0)),
            outputTokens: max(0, outputTokens - (previous?.outputTokens ?? 0)),
            reasoningOutputTokens: max(0, reasoningOutputTokens - (previous?.reasoningOutputTokens ?? 0))
        )
    }
}
