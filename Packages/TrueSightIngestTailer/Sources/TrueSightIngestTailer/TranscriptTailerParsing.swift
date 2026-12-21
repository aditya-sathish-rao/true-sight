import Foundation
import TrueSightCore

private struct DrainOutputs {
    var turns: [TurnAppended] = []
    var signals = TranscriptSignals()
}

extension TranscriptTailer {
    /// Parses complete lines and keeps the unterminated remainder for the next write.
    func drain(_ state: inout FileState, now: Date) {
        var entries: [SourceEntry] = []
        while let newline = state.pending.firstIndex(of: 0x0A) {
            let length = state.pending.distance(from: state.pending.startIndex, to: newline)
            let line = Data(state.pending.prefix(length))
            state.pending.removeFirst(length + 1)
            guard !line.isEmpty else { continue }
            entries.append(state.reader.ingest(line: line, at: now))
        }
        let batchNewestEvidence = entries.compactMap { entry in
            outcomeSupersedingDate(in: entry, now: now)
        }.max()
        var outputs = DrainOutputs()
        for entry in entries {
            process(
                entry,
                state: &state,
                now: now,
                batchNewestEvidence: batchNewestEvidence,
                outputs: &outputs
            )
        }
        let endingReplay = state.replaying && !outputs.turns.isEmpty
        for (index, turn) in outputs.turns.enumerated() {
            let endsReplay = endingReplay && index == outputs.turns.count - 1
            sink.publish(.turnAppended(endsReplay ? turn.endingReplay() : turn))
        }
        publish(outputs.signals, state: &state)
        if endingReplay {
            state.replaying = false
        }
    }

    private func outcomeSupersedingDate(in entry: SourceEntry, now: Date) -> Date? {
        var dates: [Date] = []
        if let turn = entry.turn {
            dates.append(turn.occurredAt ?? now)
        }
        if let activity = entry.activity {
            switch activity.marker {
            case .permissionReplied, .result:
                break
            default:
                dates.append(activity.date ?? now)
            }
        }
        return dates.max()
    }

    private func process(
        _ entry: SourceEntry,
        state: inout FileState,
        now: Date,
        batchNewestEvidence: Date?,
        outputs: inout DrainOutputs
    ) {
        applyMetadata(from: entry, to: &state)
        if let eventID = entry.turn?.eventID, !state.seenEventIDs.insert(eventID).inserted { return }
        outputs.signals.observe(entry, state: &state, now: now, batchNewestEvidence: batchNewestEvidence)
        guard let turn = entry.turn else { return }
        let occurredAt = turn.occurredAt ?? now
        state.lastModelName = turn.model
        // A session that went quiet and then wrote again is a new appearance for the state store.
        let replayedFromStart = state.appearanceDirty
        if !state.appeared || state.ended || replayedFromStart {
            if state.ended, !replayedFromStart {
                state.countsFromStart = false
            }
            state.appeared = true
            state.ended = false
            state.appearanceDirty = false
            publishAppearance(
                of: state,
                modelName: turn.model,
                at: occurredAt,
                isReplay: state.replaying
            )
        }
        outputs.turns.append(
            makeTurn(
                turn,
                provider: entry.provider ?? (state.provider.isEmpty ? nil : state.provider),
                state: &state,
                occurredAt: occurredAt
            )
        )
    }

    private func applyMetadata(from entry: SourceEntry, to state: inout FileState) {
        if let projectPath = entry.projectPath { state.projectPath = projectPath }
        if let provider = entry.provider { state.provider = provider }
        if let version = entry.harnessVersion, state.harnessVersion == nil { state.harnessVersion = version }
        if let modelName = entry.modelName { state.lastModelName = modelName }
        if let contextWindow = entry.modelContextWindow { state.modelContextWindow = contextWindow }
        if let nativeSession = entry.nativeSession, !nativeSession.value.isEmpty {
            state.nativeSession = nativeSession
        }
        if let uuid = entry.messageUUID { messageOwners[uuid] = state.sessionID }
        if let parentUUID = entry.parentUUID { unresolvedParentUUIDs[state.sessionID] = parentUUID }
    }

    private func makeTurn(
        _ turn: SourceTurn,
        provider: String?,
        state: inout FileState,
        occurredAt: Date
    ) -> TurnAppended {
        state.cost.add(
            turn.cost,
            tokenCount: turn.inputTokens + turn.outputTokens + turn.cacheHitTokens
        )
        state.cost.recordHarnessTotal(turn.harnessCumulativeCostUSD)
        return TurnAppended(
            sessionID: state.sessionID,
            modelName: turn.model,
            inputTokens: turn.inputTokens,
            outputTokens: turn.outputTokens,
            cacheHitTokens: turn.cacheHitTokens,
            currentContextTokens: turn.currentContextTokens,
            occurredAt: occurredAt,
            eventID: turn.eventID,
            harnessReportedCostUSD: turn.harnessCumulativeCostUSD,
            turnProviderReportedUSD: turn.cost.providerReportedUSD,
            turnHarnessReportedUSD: turn.cost.harnessReportedUSD,
            provider: provider,
            awaitsUser: turn.awaitsUser,
            maxContextWindow: turn.maxContextWindow
        )
    }

}

extension TurnAppended {
    fileprivate func endingReplay() -> TurnAppended {
        TurnAppended(
            sessionID: sessionID,
            modelName: modelName,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheHitTokens: cacheHitTokens,
            currentContextTokens: currentContextTokens,
            occurredAt: occurredAt,
            eventID: eventID,
            harnessReportedCostUSD: harnessReportedCostUSD,
            turnProviderReportedUSD: turnProviderReportedUSD,
            turnHarnessReportedUSD: turnHarnessReportedUSD,
            provider: provider,
            awaitsUser: awaitsUser,
            maxContextWindow: maxContextWindow,
            endsReplay: true
        )
    }
}
