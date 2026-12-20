import Foundation
import SurgeCore

extension TranscriptTailer {
    /// Parses complete lines and keeps the unterminated remainder for the next write.
    func drain(_ state: inout FileState, now: Date) {
        var turns: [TurnAppended] = []
        var outcomes: [RunOutcome] = []
        while let newline = state.pending.firstIndex(of: 0x0A) {
            let length = state.pending.distance(from: state.pending.startIndex, to: newline)
            let line = Data(state.pending.prefix(length))
            state.pending.removeFirst(length + 1)
            process(line, state: &state, now: now, turns: &turns, outcomes: &outcomes)
        }
        let endingReplay = state.replaying && !turns.isEmpty
        for (index, turn) in turns.enumerated() {
            let endsReplay = endingReplay && index == turns.count - 1
            sink.publish(.turnAppended(endsReplay ? turn.endingReplay() : turn))
        }
        for outcome in outcomes {
            sink.publish(.runOutcome(outcome))
        }
        if endingReplay {
            state.replaying = false
        }
    }

    private func process(
        _ line: Data,
        state: inout FileState,
        now: Date,
        turns: inout [TurnAppended],
        outcomes: inout [RunOutcome]
    ) {
        guard !line.isEmpty else { return }
        let entry = state.reader.ingest(line: line, at: now)
        applyMetadata(from: entry, to: &state)
        if let outcome = entry.outcome {
            outcomes.append(
                RunOutcome(
                    sessionID: state.sessionID,
                    kind: outcome.kind,
                    occurredAt: outcome.occurredAt ?? now
                )
            )
        }
        guard let turn = entry.turn else { return }
        // A repeated record id is the same write seen twice: branched, resumed or sub-agent work
        // can repeat one. Its tokens and its cost are already counted.
        if let eventID = turn.eventID, !state.seenEventIDs.insert(eventID).inserted {
            return
        }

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
        turns.append(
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
