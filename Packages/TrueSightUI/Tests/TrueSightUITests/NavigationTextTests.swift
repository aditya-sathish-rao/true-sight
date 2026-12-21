import Foundation
import Testing
import TrueSightCore

@testable import TrueSightUI

struct NavigationTextTests {
    @Test func tabsCarryTheirPositionAndTitle() {
        #expect(TrueSightTab.allCases.map(\.title) == ["Agents", "Usage", "Spend"])
        #expect(TrueSightTab.agents.position == 1)
        #expect(TrueSightTab.usage.position == 2)
        #expect(TrueSightTab.spend.position == 3)
        #expect(TrueSightTab.agents.accessibilityLabel == "Agents, tab, 1 of 3")
        #expect(TrueSightTab.usage.accessibilityLabel == "Usage, tab, 2 of 3")
        #expect(TrueSightTab.spend.accessibilityLabel == "Spend, tab, 3 of 3")
    }

    @Test func chipsCountAgentsAndSubAgents() {
        let chips = WorkspaceChip.make(for: TrueSightFixtures.workspaces)

        #expect(chips.map(\.title) == ["All", "true-sight", "docs-site", "true-sight-proxy"])
        #expect(chips.map(\.agentCount) == [7, 3, 2, 2])
        #expect(chips.map(\.titleWithCount) == ["All 7", "true-sight 3", "docs-site 2", "true-sight-proxy 2"])
        #expect(chips[1].countText == "3 agents")
        #expect(chips[1].accessibilityLabel == "true-sight, 3 agents")
        #expect(chips[0].accessibilityLabel == "All, 7 agents")
    }

    @Test func oneAgentReadsAsSingular() {
        #expect(WorkspaceChip(filter: .all, title: "All", agentCount: 1).countText == "1 agent")
    }

    @Test func chipsFollowTheWorkspaceOrderAndKeepTheirIdentity() {
        let chips = WorkspaceChip.make(for: TrueSightFixtures.workspaces)

        #expect(chips[0].filter == .all)
        #expect(chips[1].filter == .workspace(TrueSightFixtures.workspaces[0].id))
        #expect(chips[1].id == TrueSightFixtures.workspaces[0].id.uuidString)
        #expect(chips[0].id == "all")
    }

    @Test func theCurrentChipFollowsTheSelectionAndFallsBackToAll() {
        let chips = WorkspaceChip.make(for: TrueSightFixtures.workspaces)

        #expect(chips.current(for: .all).title == "All")
        #expect(chips.current(for: .workspace(TrueSightFixtures.workspaces[1].id)).title == "docs-site")
        #expect(chips.current(for: .workspace(UUID())).title == "All")
        #expect(chips.current(for: .workspace(UUID())).agentCount == 7)
    }

    @Test func noWorkspacesStillShowsTheAllChip() {
        let chips = WorkspaceChip.make(for: [])

        #expect(chips.count == 1)
        #expect(chips[0].titleWithCount == "All 0")
        #expect(chips[0].accessibilityLabel == "All, 0 agents")
    }

    @Test func emptyStateCopyPointsAtTheNextStep() {
        #expect(TrueSightEmptyState.prompt == "> no agents running_")
        #expect(TrueSightEmptyState.title == "No agents running")
        #expect(TrueSightEmptyState.detail == "Start Claude Code, or point workers at 127.0.0.1:8899.")
        #expect(
            TrueSightEmptyState.accessibilityLabel
                == "No agents running. Start Claude Code, or point workers at 127.0.0.1:8899."
        )
    }
}
