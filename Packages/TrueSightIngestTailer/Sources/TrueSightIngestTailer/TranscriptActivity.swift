import Foundation
import TrueSightCore

enum ActivityMarker {
    case question(String?)
    case concurrentQuestion
    case result(String?)
    case progress
    case started
    case idle
    /// A request that waits for a human decision. `requiresConfirmation` holds the request until
    /// the sweep confirms it was not resolved automatically.
    case permissionRequested(String, requiresConfirmation: Bool)
    case permissionResolved(String)
}

struct SourceActivity {
    let marker: ActivityMarker
    let date: Date?
    let model: String?
}

struct PendingPermission: Equatable {
    let date: Date
    let model: String?
    let requiresConfirmation: Bool
    var confirmed: Bool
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
            if outcome.kind == .failed || outcome.kind == .cancelled {
                state.pendingPermissions.removeAll()
                state.question = nil
            }
        }
        if entry.turn != nil || entry.outcome != nil {
            let evidence = entry.turn?.occurredAt ?? entry.outcome?.occurredAt ?? now
            if entry.turn != nil {
                state.lastUsageAt = max(evidence, state.lastUsageAt ?? .distantPast)
            }
            if evidence >= (latest?.date ?? .distantPast) {
                // Metering updates the store to Working even when a decision is still pending.
                latest =
                    state.pendingPermissions.values.contains { $0.confirmed }
                    ? Signal(activity: .waitingForYou, date: evidence, model: entry.turn?.model)
                    : nil
            }
            if evidence >= (state.question?.date ?? .distantPast) { state.question = nil }
        }
        if let signal = entry.activity { observe(signal, state: &state, now: now) }
    }

    private mutating func observe(_ signal: SourceActivity, state: inout FileState, now: Date) {
        let date = signal.date ?? now
        if let model = signal.model, !model.isEmpty {
            state.lastModelName = model
        }
        switch signal.marker {
        case .permissionRequested(let id, let requiresConfirmation):
            observePermissionRequest(
                id: id, requiresConfirmation: requiresConfirmation, signal: signal, date: date,
                state: &state
            )
        case .permissionResolved(let id):
            observePermissionResolution(id: id, signal: signal, date: date, state: &state)
        default:
            observeOther(signal, date: date, state: &state)
        }
    }

    private mutating func observePermissionRequest(
        id: String,
        requiresConfirmation: Bool,
        signal: SourceActivity,
        date: Date,
        state: inout FileState
    ) {
        guard !id.isEmpty else { return }
        if state.pendingPermissions[id] == nil {
            state.pendingPermissions[id] = PendingPermission(
                date: date,
                model: signal.model,
                requiresConfirmation: requiresConfirmation,
                confirmed: !requiresConfirmation
            )
        }
        guard state.pendingPermissions[id]?.confirmed == true else { return }
        state.question = nil
        if date >= (latest?.date ?? .distantPast) {
            latest = Signal(activity: .waitingForYou, date: date, model: signal.model)
        }
    }

    private mutating func observePermissionResolution(
        id: String,
        signal: SourceActivity,
        date: Date,
        state: inout FileState
    ) {
        guard let removed = state.pendingPermissions.removeValue(forKey: id) else { return }
        if state.pendingPermissions.isEmpty {
            latest = Signal(activity: .working, date: date, model: signal.model)
            return
        }
        let hadConfirmed = removed.confirmed || state.pendingPermissions.values.contains { $0.confirmed }
        guard hadConfirmed else { return }
        let waitingDate = max(date, state.pendingPermissions.values.map(\.date).min() ?? date)
        latest = Signal(activity: .waitingForYou, date: waitingDate, model: signal.model)
    }

    private mutating func observeOther(_ signal: SourceActivity, date: Date, state: inout FileState) {
        guard date >= (latest?.date ?? .distantPast), date >= (state.question?.date ?? .distantPast) else { return }
        switch signal.marker {
        case .question, .concurrentQuestion:
            observeQuestion(signal, date: date, state: &state)
        case .result(let id):
            observeResult(id, signal: signal, date: date, state: &state)
        case .progress:
            observeProgress(signal, date: date, state: &state)
        case .started:
            observeStarted(signal, date: date, state: &state)
        case .idle:
            observeIdle(signal, date: date, state: &state)
        case .permissionRequested, .permissionResolved:
            break
        }
    }

    private mutating func observeQuestion(_ signal: SourceActivity, date: Date, state: inout FileState) {
        state.question = SourceActivity(marker: signal.marker, date: date, model: signal.model)
        latest = Signal(activity: .waitingForYou, date: date, model: signal.model)
    }

    private mutating func observeResult(
        _ id: String?,
        signal: SourceActivity,
        date: Date,
        state: inout FileState
    ) {
        guard case .question(let pending) = state.question?.marker, pending == nil || pending == id else { return }
        state.question = nil
        latest = Signal(activity: .working, date: date, model: signal.model)
    }

    private mutating func observeProgress(_ signal: SourceActivity, date: Date, state: inout FileState) {
        guard state.appeared || state.question != nil, state.pendingPermissions.isEmpty else { return }
        state.question = nil
        latest = Signal(activity: .working, date: date, model: signal.model)
    }

    private mutating func observeStarted(_ signal: SourceActivity, date: Date, state: inout FileState) {
        guard state.pendingPermissions.isEmpty else { return }
        state.question = nil
        latest = Signal(activity: .working, date: date, model: signal.model)
    }

    private mutating func observeIdle(_ signal: SourceActivity, date: Date, state: inout FileState) {
        guard state.pendingPermissions.isEmpty else { return }
        state.question = nil
        latest = Signal(activity: .idle, date: date, model: signal.model)
    }
}

extension TranscriptTailer {
    func confirmPendingPermissions(state: inout FileState, now: Date) {
        var signals = TranscriptSignals()
        for id in state.pendingPermissions.keys.sorted() {
            guard var pending = state.pendingPermissions[id], !pending.confirmed,
                now.timeIntervalSince(pending.date) >= TailerDefaults.permissionConfirmationSeconds
            else { continue }
            pending.confirmed = true
            state.pendingPermissions[id] = pending
            if signals.latest == nil || pending.date >= (signals.latest?.date ?? .distantPast) {
                signals.latest = TranscriptSignals.Signal(
                    activity: .waitingForYou,
                    date: max(pending.date, state.lastUsageAt ?? .distantPast),
                    model: pending.model ?? state.lastModelName
                )
            }
        }
        guard signals.latest != nil else { return }
        publish(signals, state: &state)
    }

    func publish(_ signals: TranscriptSignals, state: inout FileState) {
        // A question, wait or error can be the first event, before any metered turn.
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
