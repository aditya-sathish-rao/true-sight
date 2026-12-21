import Foundation
import TrueSightCore

/// Where an agent currently sits in the tree.
struct AgentLocation {
    let projectPath: String
    let agent: AgentRecord
}

extension TrueSightStateStore {
    // MARK: - Pipeline events

    private static func makeRecord(from descriptor: SessionDescriptor) -> AgentRecord {
        AgentRecord(
            id: descriptor.id,
            provider: descriptor.provider,
            modelName: descriptor.modelName,
            phase: .working,
            phaseChangedAt: descriptor.occurredAt,
            inputTokens: 0,
            outputTokens: 0,
            cacheHitTokens: 0,
            currentContextTokens: 0,
            maxContextWindow: descriptor.maxContextWindow,
            lastTokenAt: descriptor.occurredAt,
            doneAt: nil,
            parentSessionID: descriptor.parentSessionID,
            nativeSession: descriptor.nativeSession,
            isTopLevel: descriptor.parentSessionID == nil,
            harness: descriptor.harness
        )
    }

    func merge(session descriptor: SessionDescriptor) {
        let existing = agentLocation(forID: descriptor.id)
        let previous = existing?.agent
        var agent = existing?.agent ?? Self.makeRecord(from: descriptor)
        if let harness = descriptor.harness { agent.harness = harness }
        if let nativeSession = descriptor.nativeSession, !nativeSession.value.isEmpty {
            agent.nativeSession = nativeSession
        }
        agent.countsFromStart = descriptor.countsFromStart
        agent.isReplaying = descriptor.isReplay
        // A sub-agent transcript names its parent, so it is never a peer of the session that
        // spawned it even when it was tailed first.
        if let parent = descriptor.parentSessionID, parent != agent.id {
            agent.parentSessionID = parent
            agent.isTopLevel = false
        }
        let contextWindow = contextWindowForTurn(
            reported: descriptor.maxContextWindow > 0 ? descriptor.maxContextWindow : nil,
            currentModel: existing?.agent.modelName ?? descriptor.modelName,
            currentWindow: existing?.agent.maxContextWindow ?? 0,
            newModel: descriptor.modelName
        )
        agent.recordActivity(
            at: descriptor.occurredAt,
            modelName: descriptor.modelName,
            provider: descriptor.provider,
            contextTokens: nil,
            maxContextWindow: contextWindow
        )
        fillContextWindowIfNeeded(&agent)
        if let previous, attributionChanged(from: previous, to: agent) {
            agent.attribution = nil
        }
        if let existing, existing.projectPath != descriptor.projectPath {
            removeAgent(id: descriptor.id)
        }
        replace(agent, at: descriptor.projectPath)
        resolveAttributionIfNeeded(forAgentID: descriptor.id)
    }

    func merge(turn: TurnAppended) {
        guard let rootLocation = treeRoot(forAgentID: turn.sessionID),
            agentLocation(forID: turn.sessionID) != nil
        else { return }
        // One record id is one turn, counted once for the whole session tree.
        if let eventID = turn.eventID {
            var root = rootLocation.agent
            guard root.seenEventIDs.insert(eventID).inserted else { return }
            replace(root, at: rootLocation.projectPath)
        }
        resolveAttributionIfNeeded(forAgentID: turn.sessionID)
        guard let location = agentLocation(forID: turn.sessionID) else { return }
        var agent = location.agent
        let previousProvider = agent.provider
        let previousModelName = agent.modelName
        let turnWindow = contextWindowForTurn(
            reported: turn.maxContextWindow,
            currentModel: previousModelName,
            currentWindow: agent.maxContextWindow,
            newModel: turn.modelName
        )
        recordTurnActivity(turn, agent: &agent, maxContextWindow: turnWindow)
        let providerChanged = turn.provider != nil && agent.provider != previousProvider
        let modelChanged = agent.modelName != previousModelName
        if providerChanged || modelChanged {
            _ = reattribute(&agent, at: location.projectPath, agentID: turn.sessionID)
        }
        agent.inputTokens += turn.inputTokens
        agent.outputTokens += turn.outputTokens
        agent.cacheHitTokens += turn.cacheHitTokens
        book(
            cost: &agent,
            modelName: turn.modelName,
            inputTokens: turn.inputTokens,
            outputTokens: turn.outputTokens,
            cacheHitTokens: turn.cacheHitTokens,
            providerReportedUSD: turn.turnProviderReportedUSD,
            harnessReportedUSD: turn.turnHarnessReportedUSD,
            harnessReportedCumulativeUSD: turn.harnessReportedCostUSD
        )
        if turn.endsReplay {
            agent.isReplaying = false
        }
        replace(agent, at: location.projectPath)
    }

    private func recordTurnActivity(
        _ turn: TurnAppended,
        agent: inout AgentRecord,
        maxContextWindow: Int?
    ) {
        let permissionWait = agent.phase == .waitingForYou && Self.preservesPermissionWait(agent)
        agent.recordActivity(
            at: turn.occurredAt,
            modelName: turn.modelName,
            provider: turn.provider,
            contextTokens: turn.currentContextTokens,
            maxContextWindow: maxContextWindow
        )
        applyTurnPhase(turn, to: &agent)
        if permissionWait {
            // Usage metadata never answers a permission request. Only explicit status evidence can
            // resolve a harness permission wait.
            agent.transition(to: .waitingForYou, at: turn.occurredAt)
        }
    }

    private func applyTurnPhase(_ turn: TurnAppended, to agent: inout AgentRecord) {
        guard turn.awaitsUser else { return }
        agent.transition(to: .idle(since: turn.occurredAt), at: turn.occurredAt)
    }

    private static func preservesPermissionWait(_ agent: AgentRecord) -> Bool {
        switch agent.harness?.kind {
        case .opencode, .copilotCLI: true
        default: false
        }
    }

    func merge(sessionEnded sessionID: String, at occurredAt: Date) {
        guard let location = agentLocation(forID: sessionID) else { return }
        var agent = location.agent
        switch agent.phase {
        case .waitingForYou, .finished, .failed, .cancelled, .inactive:
            return
        default:
            break
        }
        agent.transition(to: .inactive(since: occurredAt), at: occurredAt)
        replace(agent, at: location.projectPath)
    }

    /// Applies a host's explicit run verdict. Only newer evidence may move the phase.
    func merge(outcome: RunOutcome) {
        guard let location = agentLocation(forID: outcome.sessionID) else { return }
        var agent = location.agent
        let phase: AgentPhase =
            switch outcome.kind {
            case .succeeded: .finished(since: outcome.occurredAt)
            case .failed: .failed(since: outcome.occurredAt)
            case .cancelled: .cancelled(since: outcome.occurredAt)
            }
        agent.transition(to: phase, at: outcome.occurredAt)
        replace(agent, at: location.projectPath)
    }

    func merge(worker descriptor: WorkerDescriptor) {
        let existing = agentLocation(forID: descriptor.id)
        let previous = existing?.agent
        var agent =
            existing?.agent
            ?? AgentRecord(
                id: descriptor.id,
                provider: descriptor.provider,
                modelName: descriptor.modelName,
                phase: .working,
                phaseChangedAt: descriptor.occurredAt,
                inputTokens: 0,
                outputTokens: 0,
                cacheHitTokens: 0,
                currentContextTokens: 0,
                maxContextWindow: 0,
                lastTokenAt: descriptor.occurredAt,
                doneAt: nil,
                parentSessionID: descriptor.parentSessionID,
                isTopLevel: false,
                // A proxy worker is not a harness by name: it is whatever program pointed its base
                // URL at True Sight. Saying so keeps inference out of the record.
                harness: descriptor.harness
                    ?? HarnessIdentity(kind: .generic, sessionID: descriptor.id, transport: .proxy)
            )
        if descriptor.occurredAt >= agent.phaseChangedAt { agent.parentSessionID = descriptor.parentSessionID }
        if let fingerprint = descriptor.keyFingerprint, agent.keyFingerprint != fingerprint {
            agent.keyFingerprint = fingerprint
            agent.attribution = nil
        }
        let workerWindow = contextWindowForTurn(
            reported: nil,
            currentModel: agent.modelName,
            currentWindow: agent.maxContextWindow,
            newModel: descriptor.modelName
        )
        agent.recordActivity(
            at: descriptor.occurredAt,
            modelName: descriptor.modelName,
            provider: descriptor.provider,
            contextTokens: nil,
            maxContextWindow: workerWindow
        )
        fillContextWindowIfNeeded(&agent)
        if let previous, attributionChanged(from: previous, to: agent) {
            agent.attribution = nil
        }
        if let existing, existing.projectPath != descriptor.projectPath {
            removeAgent(id: descriptor.id)
        }
        replace(agent, at: descriptor.projectPath)
        resolveAttributionIfNeeded(forAgentID: descriptor.id)
    }

    func merge(usage: ProxyUsage) {
        guard let location = agentLocation(forID: usage.workerID) else { return }
        if let fingerprint = usage.keyFingerprint, location.agent.keyFingerprint != fingerprint {
            var keyed = location.agent
            keyed.keyFingerprint = fingerprint
            keyed.attribution = nil
            replace(keyed, at: location.projectPath)
        }
        guard let current = agentLocation(forID: usage.workerID) else { return }
        var agent = current.agent
        let previousProvider = agent.provider
        let previousModelName = agent.modelName
        let usageWindow = contextWindowForTurn(
            reported: nil,
            currentModel: previousModelName,
            currentWindow: agent.maxContextWindow,
            newModel: usage.modelName
        )
        agent.recordActivity(
            at: usage.occurredAt,
            modelName: usage.modelName,
            provider: usage.provider,
            contextTokens: usage.currentContextTokens,
            maxContextWindow: usageWindow
        )
        let providerChanged = agent.provider != previousProvider
        let modelChanged = agent.modelName != previousModelName
        if providerChanged || modelChanged || agent.attribution == nil {
            guard reattribute(&agent, at: current.projectPath, agentID: usage.workerID) else { return }
        }
        agent.inputTokens += usage.inputTokens
        agent.outputTokens += usage.outputTokens
        agent.cacheHitTokens += usage.cacheHitTokens
        book(
            cost: &agent,
            modelName: usage.modelName,
            inputTokens: usage.inputTokens,
            outputTokens: usage.outputTokens,
            cacheHitTokens: usage.cacheHitTokens,
            providerReportedUSD: usage.reportedCostUSD
        )
        replace(agent, at: current.projectPath)
    }

    func merge(status: AgentStatus, for agentID: String, at occurredAt: Date) {
        guard let location = agentLocation(forID: agentID) else { return }
        var agent = location.agent
        guard let phase = Self.terminalPhase(for: status) ?? Self.activePhase(for: status) else { return }
        agent.transition(to: phase, at: occurredAt)
        replace(agent, at: location.projectPath)
    }

    private static func terminalPhase(for status: AgentStatus) -> AgentPhase? {
        switch status {
        case .finished(let since): .finished(since: since)
        case .failed(let since): .failed(since: since)
        case .cancelled(let since): .cancelled(since: since)
        case .inactive(let since): .inactive(since: since)
        default: nil
        }
    }

    private static func activePhase(for status: AgentStatus) -> AgentPhase? {
        switch status {
        case .working: .working
        case .waitingForYou: .waitingForYou
        case .compacting: .compacting
        case .idle(let since): .idle(since: since)
        case .noSignal: .noSignal
        default: nil
        }
    }

    // MARK: - Records

    private func attributionChanged(from previous: AgentRecord, to agent: AgentRecord) -> Bool {
        agent.provider != previous.provider
            || agent.modelName != previous.modelName
            || agent.harness?.kind != previous.harness?.kind
    }

    /// Clears the old attribution, refreshes it and reports whether the agent is still present.
    @discardableResult
    private func reattribute(_ agent: inout AgentRecord, at projectPath: String, agentID: String) -> Bool {
        agent.attribution = nil
        replace(agent, at: projectPath)
        resolveAttributionIfNeeded(forAgentID: agentID)
        guard let refreshed = agentLocation(forID: agentID) else { return false }
        agent = refreshed.agent
        return true
    }

    private func fillContextWindowIfNeeded(_ agent: inout AgentRecord) {
        if agent.maxContextWindow == 0 {
            agent.maxContextWindow = priceBook.contextWindow(forModel: agent.modelName) ?? 0
        }
    }

    private func contextWindowForTurn(
        reported: Int?,
        currentModel: String,
        currentWindow: Int,
        newModel: String
    ) -> Int? {
        if let reported, reported > 0 { return reported }
        if newModel != currentModel {
            return priceBook.contextWindow(forModel: newModel) ?? 0
        }
        guard currentWindow == 0 else { return nil }
        return priceBook.contextWindow(forModel: newModel) ?? 0
    }

    func agentLocation(forID id: String) -> AgentLocation? {
        for projectPath in workspaceRecords.keys.sorted() {
            if let agent = workspaceRecords[projectPath]?.agents[id] {
                return AgentLocation(projectPath: projectPath, agent: agent)
            }
        }
        return nil
    }

    func replace(_ agent: AgentRecord, at projectPath: String) {
        var workspace = workspaceRecords[projectPath] ?? WorkspaceRecord(projectPath: projectPath)
        workspace.agents[agent.id] = agent
        workspaceRecords[projectPath] = workspace
    }

    func removeAgent(id: String) {
        for projectPath in workspaceRecords.keys.sorted() {
            guard
                var workspace = workspaceRecords[projectPath],
                workspace.agents.removeValue(forKey: id) != nil
            else { continue }
            workspaceRecords[projectPath] = workspace.agents.isEmpty ? nil : workspace
        }
    }

    func allAgentLocations() -> [AgentLocation] {
        var locations: [AgentLocation] = []
        for projectPath in workspaceRecords.keys.sorted() {
            guard let workspace = workspaceRecords[projectPath] else { continue }
            for id in workspace.agents.keys.sorted() {
                guard let agent = workspace.agents[id] else { continue }
                locations.append(AgentLocation(projectPath: projectPath, agent: agent))
            }
        }
        return locations
    }
}
