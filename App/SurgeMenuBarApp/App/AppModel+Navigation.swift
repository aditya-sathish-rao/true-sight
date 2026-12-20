import Foundation
import SurgeCore
import SurgeUI

extension AppModel {
    func refreshHerdrPanes() async {
        herdrPanes = await WindowFocuser.herdrPanes()
        await syncHerdrWaitingStates()
    }

    /// Herdr is a host for terminals it manages: a blocked agent is an unresolved approval or
    /// question, and losing that state resolves the request. Only live Matches by host-native
    /// session reference are used; a folder or pane title never moves an agent to Waiting.
    private func syncHerdrWaitingStates() async {
        for workspace in workspaces {
            for agent in [workspace.orchestrator] + workspace.workers {
                guard let reference = agent.nativeSession else { continue }
                guard
                    let pane = herdrPanes.first(where: {
                        $0.session?.kind == reference.kind && $0.session?.value == reference.value
                    })
                else { continue }
                if pane.agentStatus == "blocked" {
                    guard !agent.status.isTerminalOutcome, agent.status != .waitingForYou else { continue }
                    await recordHostStatus(.waitingForYou, for: agent.id, at: now)
                } else if agent.status == .waitingForYou {
                    switch pane.agentStatus {
                    case "working":
                        await recordHostStatus(.working, for: agent.id, at: now)
                    case "idle", "done":
                        await recordHostStatus(.idle(since: now), for: agent.id, at: now)
                    default:
                        break
                    }
                }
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
            let fresh = await WindowFocuser.herdrPanes()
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
