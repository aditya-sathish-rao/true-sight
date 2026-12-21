import Foundation
import TrueSightCore

/// One app currently running on the machine, described without AppKit so navigation rules can be
/// tested as plain values.
public struct RunningApp: Equatable, Sendable {
    public let identifier: String
    public let name: String?
    public let bundleIdentifier: String?
    public let isRegular: Bool
    public let isTerminated: Bool

    public init(
        identifier: String,
        name: String?,
        bundleIdentifier: String?,
        isRegular: Bool = true,
        isTerminated: Bool = false
    ) {
        self.identifier = identifier
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.isRegular = isRegular
        self.isTerminated = isTerminated
    }
}

/// Where a row's navigation action will take the user. Every case names a verified destination or
/// the folder the agent works in; nothing here guesses a window.
public enum AgentNavigationTarget: Equatable, Sendable {
    case codexThread(String)
    case herdrPane(paneID: String)
    case app(RunningApp)
    case directory(String)
}

/// The action a row offers, in the PRD's destination order.
public struct AgentNavigationAction: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case openSession
        case openParentSession
        case openApp
        case revealWorkingDirectory
    }

    public let kind: Kind
    public let target: AgentNavigationTarget

    public init(kind: Kind, target: AgentNavigationTarget) {
        self.kind = kind
        self.target = target
    }

    public var actionLabel: String {
        switch kind {
        case .openSession: "Open Session"
        case .openParentSession: "Open Parent Session"
        case .openApp: "Open App"
        case .revealWorkingDirectory: "Reveal Working Directory"
        }
    }

    /// A destination that identifies a specific session or host app, usable as a parent fallback.
    public var isVerifiedParentDestination: Bool {
        switch kind {
        case .openSession, .openApp: true
        case .openParentSession, .revealWorkingDirectory: false
        }
    }
}

/// What navigation needs to know about one agent.
public struct AgentNavigationIdentity: Equatable, Sendable {
    public let harness: HarnessIdentity.Kind?
    public let nativeSession: NativeSessionReference?
    public let projectPath: String

    public init(
        harness: HarnessIdentity.Kind?,
        nativeSession: NativeSessionReference?,
        projectPath: String
    ) {
        self.harness = harness
        self.nativeSession = nativeSession
        self.projectPath = projectPath
    }
}

/// Decides the most precise verified destination for an agent.
///
/// Order: a verified Codex Desktop thread, a unique Herdr pane matching the host-native session
/// reference, the parent session when this worker has no destination of its own, a known running
/// host app, then the project folder. A shared folder, pane title or provider alone never matches.
public enum AgentNavigation {
    static let terminalAndIDEPriority = [
        "Ghostty",
        "iTerm2",
        "Warp",
        "WezTerm",
        "kitty",
        "Alacritty",
        "Cursor",
        "Visual Studio Code",
        "Zed",
        "Terminal",
    ]

    public static func action(
        identity: AgentNavigationIdentity,
        projectExists: Bool,
        runningApps: [RunningApp],
        herdrPanes: [HerdrAgentPane] = [],
        codexHandlerInstalled: Bool = false,
        parentAction: AgentNavigationAction? = nil
    ) -> AgentNavigationAction? {
        let apps = runningApps.filter { $0.isRegular && !$0.isTerminated }
        if let threadID = verifiedCodexThreadID(
            identity.nativeSession,
            handlerInstalled: codexHandlerInstalled
        ) {
            return AgentNavigationAction(kind: .openSession, target: .codexThread(threadID))
        }
        if let pane = uniqueHerdrPane(
            for: identity.nativeSession,
            harness: identity.harness,
            panes: herdrPanes
        ) {
            return AgentNavigationAction(kind: .openSession, target: .herdrPane(paneID: pane.paneID))
        }
        if let parentAction, parentAction.isVerifiedParentDestination {
            return AgentNavigationAction(kind: .openParentSession, target: parentAction.target)
        }
        if let app = hostApp(for: identity.harness, in: apps) {
            return AgentNavigationAction(kind: .openApp, target: .app(app))
        }
        guard !identity.projectPath.isEmpty, projectExists else { return nil }
        return AgentNavigationAction(
            kind: .revealWorkingDirectory,
            target: .directory(identity.projectPath)
        )
    }

    /// `codex://threads/<thread-id>`. Only a validated UUID becomes a URL.
    public static func codexURL(threadID: String) -> URL? {
        guard UUID(uuidString: threadID) != nil else { return nil }
        return URL(string: "codex://threads/\(threadID)")
    }

    private static func verifiedCodexThreadID(
        _ reference: NativeSessionReference?,
        handlerInstalled: Bool
    ) -> String? {
        guard let reference,
            reference.host == .codexDesktop,
            reference.kind == .id,
            UUID(uuidString: reference.value) != nil,
            handlerInstalled,
            codexURL(threadID: reference.value) != nil
        else { return nil }
        return reference.value
    }

    private static func uniqueHerdrPane(
        for reference: NativeSessionReference?,
        harness: HarnessIdentity.Kind?,
        panes: [HerdrAgentPane]
    ) -> HerdrAgentPane? {
        guard let reference, !reference.value.isEmpty else { return nil }
        let matches = panes.filter { pane in
            guard let session = pane.session else { return false }
            guard session.kind == reference.kind, session.value == reference.value else { return false }
            return harnessMatches(pane: pane, harness: harness)
        }
        return matches.count == 1 ? matches[0] : nil
    }

    private static func harnessMatches(pane: HerdrAgentPane, harness: HarnessIdentity.Kind?) -> Bool {
        guard let harness else { return false }
        let labels = ([pane.agentLabel, pane.session?.host.rawValue].compactMap { $0?.lowercased() })
        let accepted = herdrLabels(for: harness)
        return labels.contains { label in accepted.contains { label.contains($0) } }
    }

    private static func herdrLabels(for harness: HarnessIdentity.Kind) -> Set<String> {
        switch harness {
        case .claudeCode: ["claude"]
        case .piAgent: ["pi"]
        case .codex: ["codex"]
        case .antigravity: ["antigravity"]
        case .opencode: ["opencode"]
        case .copilotCLI: ["copilot"]
        case .generic: []
        }
    }

    private static func hostApp(
        for harness: HarnessIdentity.Kind?,
        in apps: [RunningApp]
    ) -> RunningApp? {
        if harness == .antigravity {
            return apps.first { matches($0, query: "antigravity") }
        }
        if harness == .codex {
            if let codex = apps.first(where: { $0.bundleIdentifier == "com.openai.codex" }) {
                return codex
            }
        }
        let terminals = terminalCandidates(in: apps)
        return terminals.count == 1 ? terminals[0] : nil
    }

    private static func terminalCandidates(in apps: [RunningApp]) -> [RunningApp] {
        var result: [RunningApp] = []
        var seen: Set<String> = []
        for candidate in terminalAndIDEPriority {
            for app in apps where matches(app, query: candidate) {
                if seen.insert(app.identifier).inserted {
                    result.append(app)
                }
            }
        }
        return result
    }

    private static func matches(_ app: RunningApp, query: String) -> Bool {
        guard app.isRegular, !app.isTerminated else { return false }
        if let name = app.name, name.caseInsensitiveCompare(query) == .orderedSame {
            return true
        }
        if let bundleID = app.bundleIdentifier?.lowercased() {
            let normalized = query.lowercased()
            if bundleID == normalized || bundleID.hasSuffix(".\(normalized)") {
                return true
            }
        }
        return false
    }
}
