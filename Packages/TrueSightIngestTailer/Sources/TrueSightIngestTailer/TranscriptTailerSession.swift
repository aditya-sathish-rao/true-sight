import Foundation
import TrueSightCore

// MARK: - Session lookups

extension TranscriptTailer {
    func state(forSession sessionID: String) -> FileState? {
        files.keys.sorted().compactMap { files[$0] }.first { $0.sessionID == sessionID }
    }

    func read(from url: URL, offset: UInt64) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: offset)
            return try handle.readToEnd()
        } catch {
            return nil
        }
    }

}

// MARK: - Resume checkpoints and public queries

extension TranscriptTailer {
    /// Offsets to hand to a new tailer so it resumes from the same bytes.
    public func checkpoints() -> [TailerCheckpoint] {
        files.keys.sorted().compactMap { path in
            guard let state = files[path] else { return nil }
            let pendingBytes = UInt64(state.pending.count)
            // Resume at the start of an unterminated line so the line is read whole again.
            let offset = state.offset >= pendingBytes ? state.offset - pendingBytes : 0
            let pending = Dictionary(
                state.pendingPermissions.map { ($0.key, $0.value.date) },
                uniquingKeysWith: { _, latest in latest }
            )
            let candidates = Dictionary(
                state.candidatePermissions.map { ($0.key, $0.value.requestedAt) },
                uniquingKeysWith: { _, latest in latest }
            )
            let question = state.question.flatMap { activity -> TailerCheckpoint.PendingQuestion? in
                guard let date = activity.date else { return nil }
                switch activity.marker {
                case .question(let requestID):
                    return TailerCheckpoint.PendingQuestion(
                        date: date, requestID: requestID, concurrent: false, model: activity.model
                    )
                case .concurrentQuestion:
                    return TailerCheckpoint.PendingQuestion(
                        date: date, requestID: nil, concurrent: true, model: activity.model
                    )
                default:
                    return nil
                }
            }
            return TailerCheckpoint(
                path: path,
                offset: offset,
                pendingPermissionDates: pending,
                candidatePermissionDates: candidates,
                pendingQuestion: question,
                lastActivityDate: state.lastActivityDate
            )
        }
    }

    /// The session that spawned this sub-agent, or nil for a top-level session.
    ///
    /// Nil is also the answer when the session's source cannot supply a parent link, which
    /// `capabilities(forSession:)` reports. Nothing is inferred from a process or a workspace.
    public func parentSessionID(forSession sessionID: String) -> String? {
        state(forSession: sessionID)?.parentSessionID
    }

    /// What the session's source can supply, or nil when the session is not being tailed.
    public func capabilities(forSession sessionID: String) -> SourceCapabilities? {
        guard let state = state(forSession: sessionID) else { return nil }
        return infoByKind[state.sourceKind]?.capabilities
    }

    /// The cost recorded for a session, kept split by provenance. Nil when the session is not tailed.
    public func cost(forSession sessionID: String) -> SessionCost? {
        guard let state = state(forSession: sessionID) else { return nil }
        return state.cost.summary(sessionID: state.sessionID, provider: state.provider)
    }
}

// MARK: - Appearances and parent links

extension TranscriptTailer {
    /// A sidechain record names the top-level turn that spawned it. Once that turn's session is
    /// known, the session is re-published with the parent link so the store can attach it to the
    /// tree instead of treating it as a peer.
    func resolvePendingParents() {
        for sessionID in unresolvedParentUUIDs.keys.sorted() {
            guard let parentUUID = unresolvedParentUUIDs[sessionID],
                let parentSessionID = messageOwners[parentUUID],
                parentSessionID != sessionID
            else { continue }
            unresolvedParentUUIDs[sessionID] = nil
            guard let path = files.keys.sorted().first(where: { files[$0]?.sessionID == sessionID }),
                var state = files[path],
                state.parentSessionID == nil
            else { continue }
            state.parentSessionID = parentSessionID
            files[path] = state
            publishAppearance(of: state, modelName: state.lastModelName ?? "", at: state.lastActivity)
        }
    }

    func forgetIndexEntries(forSession sessionID: String) {
        for (uuid, owner) in messageOwners where owner == sessionID {
            messageOwners[uuid] = nil
        }
        unresolvedParentUUIDs[sessionID] = nil
    }

    func publishAppearance(
        of state: FileState,
        modelName: String,
        at occurredAt: Date,
        isReplay: Bool = false
    ) {
        sink.publish(
            .sessionAppeared(
                SessionDescriptor(
                    id: state.sessionID,
                    projectPath: state.projectPath ?? "",
                    provider: state.provider,
                    modelName: modelName,
                    maxContextWindow: state.modelContextWindow ?? pricing.contextWindow(forModel: modelName) ?? 0,
                    occurredAt: occurredAt,
                    harness: HarnessIdentity(
                        kind: state.sourceKind.harnessKind,
                        version: state.harnessVersion,
                        sessionID: state.sessionID,
                        transport: state.transport
                    ),
                    parentSessionID: state.parentSessionID,
                    nativeSession: state.nativeSession,
                    countsFromStart: state.countsFromStart,
                    isReplay: isReplay
                )
            )
        )
    }

}
