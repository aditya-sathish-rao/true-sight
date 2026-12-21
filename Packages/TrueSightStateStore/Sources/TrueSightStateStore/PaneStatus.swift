import Foundation
import TrueSightCore

public enum PaneStatus: Sendable {
    case blocked, working, idle, missing
}

extension TrueSightStateStore {
    /// Only a successful host poll can retire a wait that originated in that host.
    public func reconcilePane(_ status: PaneStatus, for agentID: String, at date: Date) {
        guard let location = agentLocation(forID: agentID) else { return }
        var agent = location.agent
        guard date >= agent.phaseChangedAt else { return }
        switch status {
        case .blocked:
            switch agent.phase {
            case .finished, .failed, .cancelled, .waitingForYou: return
            default: break
            }
            agent.transition(to: .waitingForYou, at: date)
            agent.waitingOnPane = true
        case .working, .idle:
            guard agent.waitingOnPane || (status == .working && agent.phase == .waitingForYou) else { return }
            agent.transition(to: status == .working ? .working : .idle(since: date), at: date)
        case .missing:
            guard agent.waitingOnPane else { return }
            agent.transition(to: .inactive(since: date), at: date)
        }
        replace(agent, at: location.projectPath)
        publish(now: clock())
    }
}
