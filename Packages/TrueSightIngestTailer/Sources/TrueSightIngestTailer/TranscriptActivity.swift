import Foundation
import TrueSightCore

enum ActivityMarker {
    case question(String?)
    case concurrentQuestion
    case result(String?)
    case progress
    case started
    case idle
    case permissionAsked(String)
    case permissionReplied(String)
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

    mutating func observe(
        _ entry: SourceEntry,
        state: inout FileState,
        now: Date,
        batchNewestEvidence: Date? = nil
    ) {
        if let outcome = entry.outcome {
            let outcomeDate = outcome.occurredAt ?? now
            let newestEvidence = max(
                state.lastActivityDate ?? .distantPast,
                latest?.date ?? .distantPast,
                batchNewestEvidence ?? .distantPast
            )
            if outcomeDate >= newestEvidence {
                outcomes.append(
                    RunOutcome(sessionID: state.sessionID, kind: outcome.kind, occurredAt: outcomeDate))
                if outcomeDate >= (latest?.date ?? .distantPast) { latest = nil }
                if outcomeDate >= (state.question?.date ?? .distantPast) { state.question = nil }
                clearPermissions(&state, through: outcomeDate)
                state.lastActivityDate = max(state.lastActivityDate ?? outcomeDate, outcomeDate)
            }
        }
        if let turn = entry.turn {
            let evidence = turn.occurredAt ?? now
            if let latestSignal = latest, evidence >= latestSignal.date {
                if latestSignal.activity == .working {
                    latest = Signal(activity: .working, date: evidence, model: turn.model)
                } else {
                    latest = nil
                }
            }
            if evidence >= (state.question?.date ?? .distantPast) { state.question = nil }
            state.lastActivityDate = max(state.lastActivityDate ?? evidence, evidence)
        }
        if let signal = entry.activity { observe(signal, state: &state, now: now) }
        if let turn = entry.turn, entry.outcome == nil, !state.pendingPermissions.isEmpty {
            // A metered turn is usage evidence, not an answer to a pending permission request.
            let evidence = turn.occurredAt ?? now
            let pendingDate = state.pendingPermissions.values.map(\.date).max() ?? evidence
            let waitingDate = max(evidence, pendingDate, state.lastActivityDate ?? .distantPast)
            let model = state.pendingPermissions.values.compactMap(\.model).last ?? turn.model
            latest = Signal(activity: .waitingForYou, date: waitingDate, model: model)
            state.lastActivityDate = max(state.lastActivityDate ?? waitingDate, waitingDate)
        }
    }

    private func clearPermissions(_ state: inout FileState, through date: Date) {
        for (id, permission) in state.pendingPermissions where permission.date <= date {
            state.pendingPermissions[id] = nil
        }
        for (id, candidate) in state.candidatePermissions where candidate.requestedAt <= date {
            state.candidatePermissions[id] = nil
        }
    }

    private mutating func observe(_ signal: SourceActivity, state: inout FileState, now: Date) {
        let date = signal.date ?? now
        switch signal.marker {
        case .started:
            observeStarted(signal, at: date, state: &state)
        case .idle:
            observeIdle(signal, at: date, state: &state)
        case .permissionAsked(let id):
            observePermissionAsked(id, signal: signal, at: date, state: &state, now: now)
        case .permissionReplied(let id):
            observePermissionReplied(id, signal: signal, at: date, state: &state)
        case .question, .concurrentQuestion:
            observeQuestion(signal, at: date, state: &state)
        case .result(let id):
            observeResult(id, signal: signal, at: date, state: &state)
        case .progress:
            observeProgress(signal, at: date, state: &state)
        }
    }

    private mutating func observeStarted(_ signal: SourceActivity, at date: Date, state: inout FileState) {
        guard date >= (state.lastActivityDate ?? .distantPast) else { return }
        // Verified activity does not answer a pending permission or question.
        guard state.pendingPermissions.isEmpty, state.question == nil else { return }
        state.lastActivityDate = date
        latest = Signal(activity: .working, date: date, model: signal.model)
    }

    private mutating func observeIdle(_ signal: SourceActivity, at date: Date, state: inout FileState) {
        guard date >= (state.lastActivityDate ?? .distantPast) else { return }
        guard state.pendingPermissions.isEmpty, state.question == nil else { return }
        state.lastActivityDate = date
        latest = Signal(activity: .idle, date: date, model: signal.model)
    }

    private mutating func observePermissionAsked(
        _ id: String,
        signal: SourceActivity,
        at date: Date,
        state: inout FileState,
        now: Date
    ) {
        guard !id.isEmpty else { return }
        guard state.pendingPermissions[id] == nil, state.candidatePermissions[id] == nil else { return }
        guard date >= (state.lastActivityDate ?? .distantPast) else { return }
        if state.sourceKind == .copilotCLI {
            state.candidatePermissions[id] = PermissionCandidate(
                requestedAt: date,
                model: signal.model,
                observedAt: now
            )
            return
        }
        state.pendingPermissions[id] = PendingPermission(date: date, model: signal.model)
        state.lastActivityDate = date
        latest = Signal(activity: .waitingForYou, date: date, model: signal.model)
    }

    private mutating func observePermissionReplied(
        _ id: String,
        signal: SourceActivity,
        at date: Date,
        state: inout FileState
    ) {
        guard !id.isEmpty else { return }
        if let pending = state.pendingPermissions[id] {
            guard date >= pending.date else { return }
            state.pendingPermissions[id] = nil
            state.lastActivityDate = max(state.lastActivityDate ?? date, date)
            if state.pendingPermissions.isEmpty, state.question == nil {
                latest = Signal(
                    activity: .working,
                    date: state.lastActivityDate ?? date,
                    model: signal.model ?? pending.model
                )
            }
            return
        }
        if let candidate = state.candidatePermissions[id] {
            guard date >= candidate.requestedAt else { return }
            state.candidatePermissions[id] = nil
        }
    }

    private mutating func observeQuestion(_ signal: SourceActivity, at date: Date, state: inout FileState) {
        guard date >= (latest?.date ?? .distantPast), date >= (state.question?.date ?? .distantPast) else {
            return
        }
        state.question = SourceActivity(marker: signal.marker, date: date, model: signal.model)
        state.lastActivityDate = max(state.lastActivityDate ?? date, date)
        latest = Signal(activity: .waitingForYou, date: date, model: signal.model)
    }

    private mutating func observeResult(
        _ id: String?,
        signal: SourceActivity,
        at date: Date,
        state: inout FileState
    ) {
        guard date >= (latest?.date ?? .distantPast), date >= (state.question?.date ?? .distantPast) else {
            return
        }
        guard case .question(let pending) = state.question?.marker, pending == nil || pending == id else {
            return
        }
        state.question = nil
        state.lastActivityDate = max(state.lastActivityDate ?? date, date)
        guard state.pendingPermissions.isEmpty else { return }
        latest = Signal(activity: .working, date: date, model: signal.model)
    }

    private mutating func observeProgress(_ signal: SourceActivity, at date: Date, state: inout FileState) {
        guard date >= (latest?.date ?? .distantPast), date >= (state.question?.date ?? .distantPast) else {
            return
        }
        guard state.appeared || state.question != nil || !state.pendingPermissions.isEmpty else { return }
        guard state.pendingPermissions.isEmpty else { return }
        state.question = nil
        state.lastActivityDate = max(state.lastActivityDate ?? date, date)
        latest = Signal(activity: .working, date: date, model: signal.model)
    }
}

extension TranscriptTailer {
    func publish(_ signals: TranscriptSignals, state: inout FileState) {
        // A question, permission or verified start can be the first event, before any metered turn.
        let needsAppearance = !state.appeared || state.ended || state.appearanceDirty
        let appearanceDate = signals.latest?.date ?? signals.outcomes.first?.occurredAt
        if needsAppearance, let date = appearanceDate {
            state.appeared = true
            state.ended = false
            state.replaying = false
            state.appearanceDirty = false
            let model = signals.latest?.model ?? state.lastModelName ?? "Unknown"
            if let latestModel = signals.latest?.model { state.lastModelName = latestModel }
            publishAppearance(of: state, modelName: model, at: date)
        }
        for outcome in signals.outcomes { sink.publish(.runOutcome(outcome)) }
        if let latest = signals.latest {
            if let model = latest.model { state.lastModelName = model }
            sink.publish(.status(sessionID: state.sessionID, activity: latest.activity, occurredAt: latest.date))
        }
    }
}
