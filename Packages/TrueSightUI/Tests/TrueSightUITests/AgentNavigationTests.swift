import Foundation
import Testing
import TrueSightCore

@testable import TrueSightUI

struct AgentNavigationTests {
    private let project = "/Users/dev/shared-project"
    private let threadID = "0196a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b"
    private let ghostty = RunningApp(
        identifier: "ghostty-1",
        name: "Ghostty",
        bundleIdentifier: "com.mitchellh.ghostty"
    )
    private let terminal = RunningApp(
        identifier: "terminal-1",
        name: "Terminal",
        bundleIdentifier: "com.apple.Terminal"
    )
    private let antigravity = RunningApp(
        identifier: "antigravity-1",
        name: "Antigravity",
        bundleIdentifier: "com.google.antigravity"
    )
    private let antigravityHelper = RunningApp(
        identifier: "antigravity-helper",
        name: "Antigravity Helper (Renderer)",
        bundleIdentifier: "com.google.antigravity.helper"
    )
    private let codexApp = RunningApp(
        identifier: "codex-1",
        name: "ChatGPT",
        bundleIdentifier: "com.openai.codex"
    )

    private func identity(
        _ harness: HarnessIdentity.Kind?,
        native: NativeSessionReference? = nil,
        path: String? = nil
    ) -> AgentNavigationIdentity {
        AgentNavigationIdentity(harness: harness, nativeSession: native, projectPath: path ?? project)
    }

    @Test func copilotCLIOnlyMatchesVerifiedHerdrCopilotLabels() {
        let copilotPane = HerdrAgentPane(
            paneID: "w1:p4",
            agentLabel: "copilot",
            session: NativeSessionReference(host: .generic, kind: .id, value: "session-1")
        )
        let action = AgentNavigation.action(
            identity: identity(
                .copilotCLI,
                native: NativeSessionReference(host: .generic, kind: .id, value: "session-1")
            ),
            projectExists: true,
            runningApps: [ghostty],
            herdrPanes: [copilotPane]
        )
        #expect(action?.kind == .openSession)
        #expect(action?.target == .herdrPane(paneID: "w1:p4"))

        let wrongPane = HerdrAgentPane(
            paneID: "w1:p5",
            agentLabel: "opencode",
            session: NativeSessionReference(host: .generic, kind: .id, value: "session-1")
        )
        let fallback = AgentNavigation.action(
            identity: identity(
                .copilotCLI,
                native: NativeSessionReference(host: .generic, kind: .id, value: "session-1")
            ),
            projectExists: true,
            runningApps: [ghostty],
            herdrPanes: [wrongPane]
        )
        #expect(fallback?.kind == .openApp)
    }

    @Test func codexDesktopThreadOpensTheVerifiedConversationLink() {
        let action = AgentNavigation.action(
            identity: identity(
                .codex,
                native: NativeSessionReference(host: .codexDesktop, kind: .id, value: threadID)
            ),
            projectExists: true,
            runningApps: [codexApp],
            codexHandlerInstalled: true
        )
        #expect(action?.kind == .openSession)
        #expect(action?.target == .codexThread(threadID))
        #expect(action?.actionLabel == "Open Session")
        #expect(
            AgentNavigation.codexURL(threadID: threadID)?.absoluteString
                == "codex://threads/\(threadID)"
        )
    }

    @Test func invalidCodexIdentifierOrMissingHandlerFallsBack() {
        let invalid = AgentNavigation.action(
            identity: identity(
                .codex,
                native: NativeSessionReference(host: .codexDesktop, kind: .id, value: "not-a-uuid")
            ),
            projectExists: true,
            runningApps: [codexApp],
            codexHandlerInstalled: true
        )
        #expect(invalid?.target == .app(codexApp))
        #expect(AgentNavigation.codexURL(threadID: "not-a-uuid") == nil)

        let missingHandler = AgentNavigation.action(
            identity: identity(
                .codex,
                native: NativeSessionReference(host: .codexDesktop, kind: .id, value: threadID)
            ),
            projectExists: true,
            runningApps: [codexApp],
            codexHandlerInstalled: false
        )
        #expect(missingHandler?.target == .app(codexApp))
    }

    @Test func herdrUniqueNativeSessionMatchFocusesThatPane() {
        let match = HerdrAgentPane(
            paneID: "w1:p2",
            agentLabel: "claude",
            session: NativeSessionReference(host: .claudeCode, kind: .id, value: "session-1")
        )
        let other = HerdrAgentPane(
            paneID: "w1:p3",
            agentLabel: "claude",
            session: NativeSessionReference(host: .claudeCode, kind: .id, value: "session-2")
        )
        let action = AgentNavigation.action(
            identity: identity(
                .claudeCode,
                native: NativeSessionReference(host: .claudeCode, kind: .id, value: "session-1")
            ),
            projectExists: true,
            runningApps: [ghostty],
            herdrPanes: [other, match]
        )
        #expect(action?.kind == .openSession)
        #expect(action?.target == .herdrPane(paneID: "w1:p2"))
        #expect(action?.actionLabel == "Open Session")
    }

    @Test func herdrAmbiguousOrWrongHostMatchNeverFocuses() {
        let first = HerdrAgentPane(
            paneID: "w1:p2",
            agentLabel: "claude",
            session: NativeSessionReference(host: .claudeCode, kind: .id, value: "session-1")
        )
        let second = HerdrAgentPane(
            paneID: "w1:p3",
            agentLabel: "claude",
            session: NativeSessionReference(host: .claudeCode, kind: .id, value: "session-1")
        )
        let ambiguous = AgentNavigation.action(
            identity: identity(
                .claudeCode,
                native: NativeSessionReference(host: .claudeCode, kind: .id, value: "session-1")
            ),
            projectExists: true,
            runningApps: [ghostty],
            herdrPanes: [first, second]
        )
        #expect(ambiguous?.target == .app(ghostty))

        let wrongHost = HerdrAgentPane(
            paneID: "w1:p2",
            agentLabel: "codex",
            session: NativeSessionReference(host: .codexCLI, kind: .id, value: "session-1")
        )
        let hostMismatch = AgentNavigation.action(
            identity: identity(
                .claudeCode,
                native: NativeSessionReference(host: .claudeCode, kind: .id, value: "session-1")
            ),
            projectExists: true,
            runningApps: [ghostty],
            herdrPanes: [wrongHost]
        )
        #expect(hostMismatch?.target == .app(ghostty))
    }

    @Test func workerWithoutItsOwnDestinationOpensTheVerifiedParentSession() {
        let parent = AgentNavigationAction(kind: .openSession, target: .herdrPane(paneID: "w1:p1"))
        let action = AgentNavigation.action(
            identity: identity(.codex),
            projectExists: true,
            runningApps: [ghostty],
            parentAction: parent
        )
        #expect(action?.kind == .openParentSession)
        #expect(action?.target == .herdrPane(paneID: "w1:p1"))
        #expect(action?.actionLabel == "Open Parent Session")
    }

    @Test func twoSessionsInTheSameProjectNeverResolveToASessionTab() {
        let first = AgentNavigation.action(
            identity: identity(.claudeCode),
            projectExists: true,
            runningApps: [ghostty]
        )
        let second = AgentNavigation.action(
            identity: identity(.claudeCode),
            projectExists: true,
            runningApps: [ghostty]
        )
        #expect(first?.target == .app(ghostty))
        #expect(first == second)
        #expect(first?.actionLabel == "Open App")

        let ambiguous = AgentNavigation.action(
            identity: identity(.claudeCode),
            projectExists: true,
            runningApps: [ghostty, terminal]
        )
        #expect(ambiguous?.target == .directory(project))
        #expect(ambiguous?.actionLabel == "Reveal Working Directory")
    }

    @Test func antigravityOpensItsOwnAppNotAHelper() {
        let action = AgentNavigation.action(
            identity: identity(.antigravity),
            projectExists: true,
            runningApps: [antigravityHelper, antigravity]
        )
        #expect(action?.kind == .openApp)
        #expect(action?.target == .app(antigravity))
    }

    @Test func closedOrHelperOnlyDestinationFallsBackToTheProjectDirectory() {
        let absent = AgentNavigation.action(
            identity: identity(.antigravity),
            projectExists: true,
            runningApps: []
        )
        #expect(absent?.target == .directory(project))

        let terminated = RunningApp(
            identifier: "antigravity-closed",
            name: "Antigravity",
            bundleIdentifier: "com.google.antigravity",
            isTerminated: true
        )
        let closed = AgentNavigation.action(
            identity: identity(.antigravity),
            projectExists: true,
            runningApps: [terminated, antigravityHelper]
        )
        #expect(closed?.target == .directory(project))
    }

    @Test func unavailableProjectWithoutAHostAppIsHidden() {
        let missing = AgentNavigation.action(
            identity: identity(.antigravity, path: "/Users/dev/gone"),
            projectExists: false,
            runningApps: []
        )
        #expect(missing == nil)

        let noPath = AgentNavigation.action(
            identity: identity(.claudeCode, path: ""),
            projectExists: false,
            runningApps: []
        )
        #expect(noPath == nil)
    }
}

struct HerdrAgentListParserTests {
    @Test func parsesNativeSessionIdentityAndMissingReferences() throws {
        let json = """
            {
              "id": "cli:agent:list",
              "result": {
                "agents": [
                  {
                    "agent": "codex",
                    "agent_status": "blocked",
                    "pane_id": "w1:p2",
                    "focused": true,
                    "agent_session": {
                      "source": "codex",
                      "agent": "codex",
                      "kind": "id",
                      "value": "0196a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b"
                    }
                  },
                  {
                    "agent": "pi",
                    "pane_id": "w1:p3",
                    "focused": false
                  }
                ]
              }
            }
            """
        let panes = HerdrAgentListParser.parse(data: Data(json.utf8))
        #expect(panes.count == 2)
        #expect(panes[0].paneID == "w1:p2")
        #expect(panes[0].agentLabel == "codex")
        #expect(panes[0].agentStatus == "blocked")
        #expect(
            panes[0].session
                == NativeSessionReference(
                    host: .codexCLI,
                    kind: .id,
                    value: "0196a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b"
                )
        )
        #expect(panes[1].session == nil)
    }
}

struct HerdrStatusTests {
    @Test func statusRequiresOneExactSession() {
        let piSession = NativeSessionReference(host: .piAgent, value: "shared")
        let cli = NativeSessionReference(host: .codexCLI, value: "shared")
        let other = HerdrAgentPane(paneID: "1", agentLabel: "codex", agentStatus: "blocked", session: cli)
        let matching = HerdrAgentPane(paneID: "2", agentLabel: "pi", agentStatus: "working", session: piSession)
        #expect(HerdrAgentPane.status(for: piSession, in: [other]) == nil)
        #expect(HerdrAgentPane.status(for: piSession, in: [other, matching]) == "working")
        #expect(HerdrAgentPane.status(for: piSession, in: [matching, matching]) == nil)
    }

    @Test func invalidPollIsDifferentFromNoPanes() {
        #expect(HerdrAgentListParser.snapshot(data: Data("{}".utf8)) == nil)
        let empty = Data(#"{"result":{"agents":[]}}"#.utf8)
        #expect(HerdrAgentListParser.snapshot(data: empty) == [])
    }

    @Test func copilotIsNotPi() {
        let json = """
            {"result":{"agents":[{"pane_id":"1","agent":"copilot","agent_session":{"kind":"id","value":"x"}}]}}
            """
        let panes = HerdrAgentListParser.parse(data: Data(json.utf8))
        #expect(panes.first?.session?.host == .generic)
    }
}
