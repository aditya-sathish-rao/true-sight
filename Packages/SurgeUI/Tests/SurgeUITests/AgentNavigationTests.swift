import Foundation
import SurgeCore
import Testing

@testable import SurgeUI

struct AgentNavigationTests {
    private let project = "/Users/dev/shared-project"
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

    @Test func twoSessionsInTheSameProjectNeverResolveToASessionTab() {
        let first = AgentNavigation.action(
            harness: .claudeCode,
            projectPath: project,
            projectExists: true,
            runningApps: [ghostty]
        )
        let second = AgentNavigation.action(
            harness: .claudeCode,
            projectPath: project,
            projectExists: true,
            runningApps: [ghostty]
        )

        #expect(first == .openApp(ghostty))
        #expect(first == second)
        #expect(first.actionLabel == "Open App")

        let ambiguous = AgentNavigation.action(
            harness: .claudeCode,
            projectPath: project,
            projectExists: true,
            runningApps: [ghostty, terminal]
        )
        #expect(ambiguous == .revealDirectory(project))
        #expect(ambiguous.actionLabel == "Reveal Working Directory")
    }

    @Test func antigravityOpensItsOwnAppNotAHelper() {
        let action = AgentNavigation.action(
            harness: .antigravity,
            projectPath: project,
            projectExists: true,
            runningApps: [antigravityHelper, antigravity]
        )

        #expect(action == .openApp(antigravity))
        #expect(action.actionLabel == "Open App")
    }

    @Test func closedOrHelperOnlyDestinationFallsBackToTheProjectDirectory() {
        let absent = AgentNavigation.action(
            harness: .antigravity,
            projectPath: project,
            projectExists: true,
            runningApps: []
        )
        #expect(absent == .revealDirectory(project))

        let terminated = RunningApp(
            identifier: "antigravity-closed",
            name: "Antigravity",
            bundleIdentifier: "com.google.antigravity",
            isTerminated: true
        )
        let closed = AgentNavigation.action(
            harness: .antigravity,
            projectPath: project,
            projectExists: true,
            runningApps: [terminated, antigravityHelper]
        )
        #expect(closed == .revealDirectory(project))
    }

    @Test func unavailableProjectWithoutAHostAppIsUnavailable() {
        let missing = AgentNavigation.action(
            harness: .antigravity,
            projectPath: "/Users/dev/gone",
            projectExists: false,
            runningApps: []
        )
        #expect(missing == .unavailable)
        #expect(missing.isAvailable == false)

        let noPath = AgentNavigation.action(
            harness: .claudeCode,
            projectPath: "",
            projectExists: false,
            runningApps: []
        )
        #expect(noPath.isAvailable == false)
    }
}
