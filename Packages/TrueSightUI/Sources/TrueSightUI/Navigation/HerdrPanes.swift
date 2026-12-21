import Foundation
import TrueSightCore

/// One live Herdr agent pane, with the native session identity Herdr reports for it.
public struct HerdrAgentPane: Equatable, Sendable {
    public let paneID: String
    public let agentLabel: String?
    public let agentStatus: String?
    public let session: NativeSessionReference?
    public let focused: Bool

    public static func status(for reference: NativeSessionReference, in panes: [Self]) -> String? {
        guard reference.host != .generic, !reference.value.isEmpty else { return nil }
        let matches = panes.filter { $0.session == reference }
        guard matches.count == 1 else { return nil }
        return matches.first?.agentStatus
    }

    public init(
        paneID: String,
        agentLabel: String?,
        agentStatus: String? = nil,
        session: NativeSessionReference?,
        focused: Bool = false
    ) {
        self.paneID = paneID
        self.agentLabel = agentLabel
        self.agentStatus = agentStatus
        self.session = session
        self.focused = focused
    }
}

/// Parses `herdr agent list` output at the boundary. Missing or malformed identity stays nil
/// rather than being inferred from the folder or pane title.
public enum HerdrAgentListParser {
    public static func parse(data: Data) -> [HerdrAgentPane] {
        snapshot(data: data) ?? []
    }

    public static func snapshot(data: Data) -> [HerdrAgentPane]? {
        guard let response = try? JSONDecoder().decode(HerdrAgentListResponse.self, from: data),
            let agents = response.result?.agents
        else { return nil }
        return agents.compactMap { agent in
            guard let paneID = agent.paneID, !paneID.isEmpty else { return nil }
            return HerdrAgentPane(
                paneID: paneID,
                agentLabel: agent.agent,
                agentStatus: agent.agentStatus,
                session: session(from: agent),
                focused: agent.focused == true
            )
        }
    }

    private static func session(from agent: HerdrAgent) -> NativeSessionReference? {
        guard let raw = agent.agentSession,
            let kind = NativeSessionReference.Kind(rawValue: raw.kind),
            !raw.value.isEmpty
        else { return nil }
        let label = raw.agent ?? agent.agent ?? ""
        return NativeSessionReference(
            host: host(forHerdrLabel: label),
            kind: kind,
            value: raw.value
        )
    }

    private static func host(forHerdrLabel label: String) -> NativeSessionReference.Host {
        let normalized = label.lowercased()
        if normalized.contains("claude") { return .claudeCode }
        if normalized.contains("codex") { return .codexCLI }
        if normalized.contains("antigravity") { return .antigravity }
        if normalized.split(whereSeparator: { !$0.isLetter }).contains("pi") { return .piAgent }
        return .generic
    }

}

private struct HerdrAgentListResponse: Decodable {
    let result: HerdrAgentListResult?
}

private struct HerdrAgentListResult: Decodable {
    let agents: [HerdrAgent]?
}

private struct HerdrAgent: Decodable {
    let paneID: String?
    let agent: String?
    let agentStatus: String?
    let focused: Bool?
    let agentSession: HerdrAgentSession?

    enum CodingKeys: String, CodingKey {
        case paneID = "pane_id"
        case agent
        case agentStatus = "agent_status"
        case focused
        case agentSession = "agent_session"
    }
}

private struct HerdrAgentSession: Decodable {
    let agent: String?
    let kind: String
    let value: String
}
