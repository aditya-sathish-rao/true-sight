import Foundation
import TrueSightCore

/// The part of one transcript JSON line the tailer reads.
///
/// Tool blocks expose structural metadata only. No prompt, response text, arguments or tool output are decoded.
struct TranscriptRecord: Decodable {
    static let provider = "anthropic"
    /// Claude Code writes bookkeeping messages under this model name. They are not model turns.
    static let syntheticModel = "<synthetic>"

    let type: String?
    let cwd: String?
    let timestamp: String?
    let message: TranscriptMessage?
    /// The id of this record, used to de-duplicate repeated writes.
    let uuid: String?
    /// The record this one follows. A sidechain turn points at the turn that spawned it.
    let parentUuid: String?
    /// True for a turn written by a sub-agent rather than the top-level session.
    let isSidechain: Bool?
    let sessionId: String?
    let version: String?
    /// The harness's own running total for the session, written on a `cost-state` record.
    let totalCostUSD: Double?
    /// True when the harness could not price every turn it counted, so its total is not trusted.
    let hasUnknownModelCost: Bool?
    /// The result record's own subtype, when this line is a result.
    let subtype: String?
    /// True when the harness reports the result as an error.
    let isError: Bool?
    let legacyError: Bool?

    enum CodingKeys: String, CodingKey {
        case type
        case cwd
        case timestamp
        case message
        case uuid
        case parentUuid
        case isSidechain
        case sessionId
        case version
        case totalCostUSD
        case hasUnknownModelCost
        case subtype
        case isError = "is_error"
        case legacyError = "isError"
    }

    /// The metadata and numbers one line contributes, if any.
    struct ParsedEntry {
        let projectPath: String?
        let turn: ParsedTurn?
        /// The harness's running cost when this line carried one.
        let harnessCostUSD: Double?
        /// A host-confirmed run outcome, when this line carried one.
        let outcome: SourceOutcome?
    }

    struct ParsedTurn {
        let model: String
        let inputTokens: Int
        let outputTokens: Int
        let cacheReadTokens: Int
        let cacheCreationTokens: Int
        let occurredAt: Date?
        let awaitsUser: Bool
    }

    func parse() -> ParsedEntry {
        if type == "cost-state" {
            // The harness's own running total. It is computed at Anthropic list prices, so it is
            // only the bill when Anthropic is the account that pays.
            let reported = hasUnknownModelCost == true ? nil : totalCostUSD
            return ParsedEntry(
                projectPath: workingDirectory,
                turn: nil,
                harnessCostUSD: reported,
                outcome: nil
            )
        }
        if type == "result" {
            return ParsedEntry(
                projectPath: workingDirectory,
                turn: nil,
                harnessCostUSD: nil,
                outcome: hostOutcome
            )
        }
        guard
            type == "assistant",
            let message,
            let usage = message.usage,
            usage.describesTurn,
            let model = message.model,
            !model.isEmpty,
            model != TranscriptRecord.syntheticModel
        else {
            return ParsedEntry(
                projectPath: workingDirectory,
                turn: nil,
                harnessCostUSD: nil,
                outcome: nil
            )
        }
        return ParsedEntry(
            projectPath: workingDirectory,
            turn: ParsedTurn(
                model: model,
                inputTokens: usage.inputTokens ?? 0,
                outputTokens: usage.outputTokens ?? 0,
                cacheReadTokens: usage.cacheReadInputTokens ?? 0,
                cacheCreationTokens: usage.cacheCreationInputTokens ?? 0,
                occurredAt: timestamp.flatMap(TranscriptTimestamp.parse),
                awaitsUser: message.stopReason == "end_turn" && isSidechain != true
            ),
            harnessCostUSD: nil,
            outcome: nil
        )
    }

    /// Only an explicit result verifies success, failure or cancellation. An assistant end_turn is
    /// a normal end of turn and settles to Idle instead.
    private var hostOutcome: SourceOutcome? {
        let occurredAt = timestamp.flatMap(TranscriptTimestamp.parse)
        let normalized = subtype?.lowercased() ?? ""
        if isError == true || legacyError == true || normalized.contains("error") {
            return SourceOutcome(kind: .failed, occurredAt: occurredAt)
        }
        if normalized.contains("interrupt") || normalized.contains("cancel") {
            return SourceOutcome(kind: .cancelled, occurredAt: occurredAt)
        }
        if normalized == "success" {
            return SourceOutcome(kind: .succeeded, occurredAt: occurredAt)
        }
        return nil
    }

    private var workingDirectory: String? {
        guard let cwd, !cwd.isEmpty else { return nil }
        return cwd
    }
}

/// The assistant message metadata of one transcript line.
struct TranscriptMessage: Decodable {
    let content: ToolBlocks?
    let model: String?
    let usage: TranscriptUsage?
    let stopReason: String?

    enum CodingKeys: String, CodingKey {
        case content
        case model
        case usage
        case stopReason = "stop_reason"
    }
}

/// The token counts of one model response, in Claude Code's field names.
struct TranscriptUsage: Decodable {
    let inputTokens: Int?
    let outputTokens: Int?
    let cacheReadInputTokens: Int?
    let cacheCreationInputTokens: Int?

    /// True when the entry carries token counts, whatever their value.
    var describesTurn: Bool {
        inputTokens != nil || outputTokens != nil
    }

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadInputTokens = "cache_read_input_tokens"
        case cacheCreationInputTokens = "cache_creation_input_tokens"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        inputTokens = TokenCount.int(in: container, forKey: .inputTokens)
        outputTokens = TokenCount.int(in: container, forKey: .outputTokens)
        cacheReadInputTokens = TokenCount.int(in: container, forKey: .cacheReadInputTokens)
        cacheCreationInputTokens = TokenCount.int(in: container, forKey: .cacheCreationInputTokens)
    }
}
