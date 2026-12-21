import Foundation
import TrueSightCore
import TrueSightStateStore
import TrueSightUI

extension AppModel {
    func refreshHerdrPanes() async {
        guard !refreshingPanes, !isPaused else { return }
        refreshingPanes = true
        defer { refreshingPanes = false }
        let sampledAt = clock()
        guard let panes = await WindowFocuser.herdrPanes(), !isPaused else { return }
        herdrPanes = panes
        for workspace in workspaces {
            for agent in [workspace.orchestrator] + workspace.workers {
                guard let reference = agent.nativeSession else { continue }
                let status: PaneStatus
                switch HerdrAgentPane.status(for: reference, in: panes) {
                case "blocked": status = .blocked
                case "working": status = .working
                case "idle", "done": status = .idle
                case nil where !panes.contains(where: { $0.session == reference }): status = .missing
                default: continue
                }
                await store.reconcilePane(status, for: agent.id, at: sampledAt)
            }
        }
    }

    // MARK: - Session navigation

    func navigationAction(
        for agent: AgentNode,
        in workspace: WorkspaceSession
    ) -> AgentNavigationAction? {
        let parentAction = parentAgent(of: agent, in: workspace).flatMap { parent in
            WindowFocuser.action(
                identity: identity(for: parent, in: workspace),
                herdrPanes: herdrPanes
            )
        }
        return WindowFocuser.action(
            identity: identity(for: agent, in: workspace),
            parentAction: parentAction,
            herdrPanes: herdrPanes
        )
    }

    func navigate(_ agent: AgentNode, in workspace: WorkspaceSession) {
        Task {
            let fresh = await WindowFocuser.herdrPanes() ?? []
            herdrPanes = fresh
            let parentAction = parentAgent(of: agent, in: workspace).flatMap { parent in
                WindowFocuser.action(
                    identity: identity(for: parent, in: workspace),
                    herdrPanes: fresh
                )
            }
            guard
                let action = WindowFocuser.action(
                    identity: identity(for: agent, in: workspace),
                    parentAction: parentAction,
                    herdrPanes: fresh
                )
            else { return }
            await WindowFocuser.perform(action)
        }
    }

    /// A notification click resolves the destination again; an expired row opens the panel.
    func openAgent(id: String) {
        for workspace in workspaces {
            let agents = [workspace.orchestrator] + workspace.workers
            if let agent = agents.first(where: { $0.id == id }) {
                navigate(agent, in: workspace)
                return
            }
        }
        detach(filter: .all)
    }

    private func parentAgent(of agent: AgentNode, in workspace: WorkspaceSession) -> AgentNode? {
        guard let parentID = agent.parentSessionID, parentID != agent.id else { return nil }
        if workspace.orchestrator.id == parentID { return workspace.orchestrator }
        return workspace.workers.first { $0.id == parentID }
    }

    private func identity(
        for agent: AgentNode,
        in workspace: WorkspaceSession
    ) -> AgentNavigationIdentity {
        AgentNavigationIdentity(
            harness: agent.harness?.kind,
            nativeSession: agent.nativeSession,
            projectPath: workspace.projectPath
        )
    }
}
