import Foundation
import TrueSightCore

extension TranscriptTailer {
    func restoreActivityState(
        for file: SourceFile,
        offset: UInt64,
        from adapter: any TranscriptSourceAdapter,
        into state: inout FileState,
        now: Date
    ) {
        guard let checkpoint = initialCheckpoints[file.path] else { return }
        if hasExplicitWaitState(checkpoint) {
            restoreExplicitWaitState(from: checkpoint, into: &state, now: now)
            return
        }
        guard offset > 0 else { return }
        // Older checkpoints carried only a byte offset. Replay the prefix silently to recover any
        // unresolved permission wait without publishing historical turns or alerts.
        let tracking = reconstructActivityState(for: file, offset: offset, from: adapter, now: now)
        state.pendingPermissions = tracking.pendingPermissions
        state.candidatePermissions = tracking.candidatePermissions
        state.question = tracking.question
        let watermarks = [tracking.lastActivityDate, checkpoint.lastActivityDate].compactMap { $0 }
        state.lastActivityDate = watermarks.max()
    }

    private func hasExplicitWaitState(_ checkpoint: TailerCheckpoint) -> Bool {
        checkpoint.pendingPermissionDates != nil
            || checkpoint.candidatePermissionDates != nil
            || checkpoint.pendingQuestion != nil
            || checkpoint.lastActivityDate != nil
    }

    private func restoreExplicitWaitState(
        from checkpoint: TailerCheckpoint,
        into state: inout FileState,
        now: Date
    ) {
        restorePendingPermissions(from: checkpoint, into: &state)
        restoreCandidatePermissions(from: checkpoint, into: &state, now: now)
        restorePendingQuestion(from: checkpoint, into: &state)
        if let watermark = checkpoint.lastActivityDate {
            state.lastActivityDate = max(state.lastActivityDate ?? watermark, watermark)
        }
    }

    private func restorePendingPermissions(
        from checkpoint: TailerCheckpoint,
        into state: inout FileState
    ) {
        guard let dates = checkpoint.pendingPermissionDates else { return }
        for (id, date) in dates {
            state.pendingPermissions[id] = PendingPermission(date: date, model: nil)
        }
        if let latest = dates.values.max() {
            state.lastActivityDate = max(state.lastActivityDate ?? latest, latest)
        }
    }

    private func restoreCandidatePermissions(
        from checkpoint: TailerCheckpoint,
        into state: inout FileState,
        now: Date
    ) {
        guard let candidates = checkpoint.candidatePermissionDates else { return }
        for (id, date) in candidates {
            state.candidatePermissions[id] = PermissionCandidate(
                requestedAt: date,
                model: nil,
                observedAt: now
            )
        }
        if let latest = candidates.values.max() {
            state.lastActivityDate = max(state.lastActivityDate ?? latest, latest)
        }
    }

    private func restorePendingQuestion(
        from checkpoint: TailerCheckpoint,
        into state: inout FileState
    ) {
        guard let pendingQuestion = checkpoint.pendingQuestion else { return }
        let marker: ActivityMarker =
            pendingQuestion.concurrent
            ? .concurrentQuestion
            : .question(pendingQuestion.requestID)
        state.question = SourceActivity(
            marker: marker,
            date: pendingQuestion.date,
            model: pendingQuestion.model
        )
        state.lastActivityDate = max(
            state.lastActivityDate ?? pendingQuestion.date,
            pendingQuestion.date
        )
    }

    private func reconstructActivityState(
        for file: SourceFile,
        offset: UInt64,
        from adapter: any TranscriptSourceAdapter,
        now: Date
    ) -> FileState {
        var reader = adapter.makeReader(sessionID: file.sessionID)
        var tracking = FileState(
            sourceKind: adapter.info.kind,
            provider: adapter.info.provider,
            transport: adapter.info.capabilities.transport.harnessTransport,
            sessionID: file.sessionID,
            parentSessionID: file.parentSessionID,
            projectPath: nil,
            harnessVersion: nil,
            nativeSession: nil,
            modelContextWindow: nil,
            lastModelName: nil,
            reader: reader,
            offset: 0,
            pending: Data(),
            fileNumber: nil,
            appeared: true,
            ended: false,
            lastActivity: now,
            cost: SessionCostAccumulator(),
            seenEventIDs: [],
            countsFromStart: true,
            appearanceDirty: false,
            replaying: false
        )
        guard let handle = try? FileHandle(forReadingFrom: file.url) else { return tracking }
        defer { try? handle.close() }
        guard let length = Int(exactly: offset), length > 0 else { return tracking }
        try? handle.seek(toOffset: 0)
        guard let data = try? handle.read(upToCount: length), data.isEmpty == false else { return tracking }
        var signals = TranscriptSignals()
        var start = data.startIndex
        while let newline = data[start...].firstIndex(of: 0x0A) {
            let line = Data(data[start..<newline])
            start = data.index(after: newline)
            guard !line.isEmpty else { continue }
            let entry = reader.ingest(line: line, at: now)
            if let turn = entry.turn, let eventID = turn.eventID {
                guard tracking.seenEventIDs.insert(eventID).inserted else { continue }
            }
            if let projectPath = entry.projectPath { tracking.projectPath = projectPath }
            if let harnessVersion = entry.harnessVersion { tracking.harnessVersion = harnessVersion }
            signals.observe(entry, state: &tracking, now: now)
        }
        tracking.reader = reader
        return tracking
    }

}

extension TranscriptTailer {
    func publishRestoredWaits() {
        for path in files.keys.sorted() {
            guard let state = files[path], !state.appeared else { continue }
            let pending = !state.pendingPermissions.isEmpty || state.question != nil
            guard pending else { continue }
            let dates = [
                state.pendingPermissions.values.map(\.date).max(),
                state.question?.date,
                state.lastActivityDate,
            ].compactMap { $0 }
            guard let date = dates.max() else { continue }
            let model =
                state.pendingPermissions.values.compactMap(\.model).first ?? state.question?.model
            publishWaitingIfNeeded(for: path, model: model, at: date)
        }
    }

    /// Promotes Copilot permission candidates that stayed unresolved past the grace window. Reading
    /// new bytes first means an automatic approval in the next batch never raises a wait.
    func confirmCandidatePermissions(now: Date) {
        for path in files.keys.sorted() {
            guard var state = files[path] else { continue }
            let eligible = state.candidatePermissions.filter { _, candidate in
                now.timeIntervalSince(candidate.observedAt) >= TailerDefaults.permissionCandidateGraceSeconds
            }
            guard eligible.isEmpty == false else { continue }
            let wasWaiting = !state.pendingPermissions.isEmpty || state.question != nil
            var confirmedDate = state.lastActivityDate ?? .distantPast
            var confirmedModel: String?
            for (id, candidate) in eligible {
                state.candidatePermissions[id] = nil
                state.pendingPermissions[id] = PendingPermission(
                    date: candidate.requestedAt,
                    model: candidate.model
                )
                confirmedDate = max(confirmedDate, candidate.requestedAt)
                confirmedModel = candidate.model ?? confirmedModel
            }
            state.lastActivityDate = max(state.lastActivityDate ?? confirmedDate, confirmedDate)
            files[path] = state
            if !wasWaiting {
                publishWaitingIfNeeded(for: path, model: confirmedModel, at: confirmedDate)
            }
        }
    }

    private func publishWaitingIfNeeded(for path: String, model: String?, at date: Date) {
        guard var state = files[path] else { return }
        if !state.appeared || state.ended {
            state.appeared = true
            state.ended = false
            state.replaying = false
            state.appearanceDirty = false
            if let model { state.lastModelName = model }
            files[path] = state
            publishAppearance(
                of: state,
                modelName: model ?? state.lastModelName ?? "Unknown",
                at: date
            )
        } else {
            if let model { state.lastModelName = model }
            files[path] = state
        }
        sink.publish(.status(sessionID: state.sessionID, activity: .waitingForYou, occurredAt: date))
    }
}
