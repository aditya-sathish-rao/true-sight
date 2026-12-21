import Foundation
import TrueSightCore

enum ActivityMarker {
    case question(String?)
    case concurrentQuestion
    case result(String?)
    case progress
}

struct SourceActivity {
    let marker: ActivityMarker
    let date: Date?
    let model: String?
}

private struct ToolBlock: Decodable {
    let type: String?
    let name: String?
    let id: String?
    let toolUseID: String?

    enum CodingKeys: String, CodingKey {
        case type, name, id
        case toolUseID = "tool_use_id"
    }
}

// Only inspect structural fields of tool blocks. String messages, text and arguments are skipped.
struct ToolBlocks: Decodable {
    private let blocks: [ToolBlock]

    init(from decoder: Decoder) throws {
        blocks = (try? [ToolBlock](from: decoder)) ?? []
    }

    func question(type: String) -> ActivityMarker? {
        guard let block = blocks.first(where: { $0.type == type && Self.isQuestion($0.name) }) else { return nil }
        return .question(block.id)
    }

    static func isQuestion(_ name: String?) -> Bool {
        switch name {
        case "AskUserQuestion", "ask_question", "request_user_input", "ask_user_question": true
        default: false
        }
    }

    var reply: ActivityMarker {
        guard let result = blocks.first(where: { $0.type == "tool_result" }) else { return .progress }
        return .result(result.toolUseID)
    }
}

extension SourceEntry {
    func reporting(_ marker: ActivityMarker?, at date: Date?, model: String?) -> Self {
        guard let marker else { return self }
        var entry = self
        entry.activity = SourceActivity(marker: marker, date: date, model: model)
        return entry
    }
}

struct TranscriptSignals {
    var outcomes: [RunOutcome] = []
    struct Signal {
        let activity: TranscriptActivity
        let date: Date
        let model: String?
    }

    var latest: Signal?

    mutating func observe(_ entry: SourceEntry, state: inout FileState, now: Date) {
        if let outcome = entry.outcome {
            outcomes.append(
                RunOutcome(sessionID: state.sessionID, kind: outcome.kind, occurredAt: outcome.occurredAt ?? now))
        }
        if entry.turn != nil || entry.outcome != nil {
            let evidence = entry.turn?.occurredAt ?? entry.outcome?.occurredAt ?? now
            if evidence >= (latest?.date ?? .distantPast) { latest = nil }
            if evidence >= (state.question?.date ?? .distantPast) { state.question = nil }
        }
        if let signal = entry.activity { observe(signal, state: &state, now: now) }
    }

    private mutating func observe(_ signal: SourceActivity, state: inout FileState, now: Date) {
        let date = signal.date ?? now
        guard date >= (latest?.date ?? .distantPast), date >= (state.question?.date ?? .distantPast) else { return }
        switch signal.marker {
        case .question, .concurrentQuestion:
            state.question = SourceActivity(marker: signal.marker, date: date, model: signal.model)
            latest = Signal(activity: .waitingForYou, date: date, model: signal.model)
        case .result(let id):
            guard case .question(let pending) = state.question?.marker, pending == nil || pending == id else { return }
            state.question = nil
            latest = Signal(activity: .working, date: date, model: signal.model)
        case .progress:
            guard state.appeared || state.question != nil else { return }
            state.question = nil
            latest = Signal(activity: .working, date: date, model: signal.model)
        }
    }
}

extension TranscriptTailer {
    func publish(_ signals: TranscriptSignals, state: inout FileState) {
        // A question or an error can be the first event, before any metered turn.
        if !state.appeared || state.ended, let date = signals.latest?.date ?? signals.outcomes.first?.occurredAt {
            state.appeared = true
            state.ended = false
            state.replaying = false
            publishAppearance(of: state, modelName: signals.latest?.model ?? state.lastModelName ?? "Unknown", at: date)
        }
        for outcome in signals.outcomes { sink.publish(.runOutcome(outcome)) }
        if let latest = signals.latest {
            sink.publish(.status(sessionID: state.sessionID, activity: latest.activity, occurredAt: latest.date))
        }
    }
}
