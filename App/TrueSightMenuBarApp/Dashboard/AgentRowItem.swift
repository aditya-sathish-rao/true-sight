import AppKit
import SwiftUI
import TrueSightCore
import TrueSightStateStore
import TrueSightUI

/// One agent row, its inline detail when expanded, and its utility menu.
struct AgentRowItem: View {
    let model: AppModel
    let workspace: WorkspaceSession
    let agent: AgentNode
    let isSubAgent: Bool
    @Binding var expandedAgentID: String?
    @FocusState.Binding var focusedAgentID: String?
    let onMoveFocus: (Int) -> Void
    let onInteraction: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast {
        appearance?.contrast ?? systemContrast
    }

    private var isExpanded: Bool { expandedAgentID == agent.id }

    private var navigationAction: AgentNavigationAction? {
        model.navigationAction(for: agent, in: workspace)
    }

    private var navigationLabel: String {
        guard let navigationAction else { return "Open Session" }
        return navigationAction.kind == .revealWorkingDirectory
            ? "Reveal Working Directory in Finder"
            : navigationAction.actionLabel
    }

    private var showsRevealAction: Bool {
        navigationAction?.kind == .openSession || navigationAction?.kind == .openApp
    }

    private var muteActionLabel: String {
        model.isMuted(agent.id) ? "Unmute Alerts for This Agent" : "Mute Alerts for This Agent"
    }

    private var presentation: AgentRowPresentation {
        AgentRowPresentation(
            agent: agent,
            workspaceName: workspace.name,
            tokensPerSecond: model.tokensPerSecond(for: agent.id),
            now: model.now,
            kind: isSubAgent
                ? .subAgent(parentName: AgentRowPresentation.displayName(forModel: workspace.orchestrator.modelName))
                : .agent
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AgentRow(
                presentation,
                onJumpToWindow: navigationAction == nil ? nil : { navigate() },
                navigationLabel: navigationLabel
            )
            .contentShape(Rectangle())
            .onTapGesture {
                focusedAgentID = agent.id
                toggleExpanded()
            }
            .focusable()
            .focused($focusedAgentID, equals: agent.id)
            .onKeyPress(.return) {
                toggleExpanded()
                return .handled
            }
            .onKeyPress(.space) {
                toggleExpanded()
                return .handled
            }
            .onKeyPress(.upArrow) {
                onMoveFocus(-1)
                return .handled
            }
            .onKeyPress(.downArrow) {
                onMoveFocus(1)
                return .handled
            }
            .onKeyPress("c", phases: .down) { press in
                guard press.modifiers.contains(.command) else { return .ignored }
                copySessionID()
                return .handled
            }
            .contextMenu { menuItems }
            .accessibilityHint(isExpanded ? "Press Return to hide details" : "Press Return to show details")
            .accessibilityAction(named: Text(verbatim: isExpanded ? "Hide details" : "Show details")) {
                toggleExpanded()
            }
            .accessibilityAction(named: Text(verbatim: "Copy Session ID")) {
                copySessionID()
            }
            .accessibilityAction(named: Text(verbatim: muteActionLabel)) {
                model.toggleMute(agent.id)
            }
            .accessibilityActionIf(navigationAction != nil, named: navigationLabel) {
                navigate()
            }
            .accessibilityActionIf(showsRevealAction, named: "Reveal Working Directory in Finder") {
                revealWorkingDirectory()
            }
            if isExpanded {
                detail
            }
        }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
            detailLine("Model ID", agent.modelName, monospaced: true)
            detailLine("Spend", TrueSightFormatting.spend(agent.spendFigure))
            if let billing = presentation.billingText {
                detailLine("Billed to", billing)
            }
            if let harness = presentation.harnessText {
                detailLine("Harness", harness)
            }
            detailLine("Tokens", TokenCounts.text(for: agent))
            detailLine("Session ID", agent.id, monospaced: true)
            detailLine("Working directory", workspace.projectPath, monospaced: true)
        }
        .padding(.leading, isSubAgent ? AgentRowMetrics.subAgentIndent : 0)
        .padding(.vertical, TrueSightSpacing.space1)
        .accessibilityElement(children: .combine)
    }

    private func detailLine(_ title: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: TrueSightSpacing.space2) {
            Text(title)
                .font(TrueSightTypography.label)
                .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
            Text(value)
                .font(monospaced ? TrueSightTypography.path : TrueSightTypography.meta)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        if navigationAction != nil {
            Button(navigationLabel) {
                navigate()
            }
            if showsRevealAction {
                Button("Reveal Working Directory in Finder") {
                    revealWorkingDirectory()
                }
            }
        }
        Button("Copy Session ID") {
            copySessionID()
        }
        Button(muteActionLabel) {
            model.toggleMute(agent.id)
        }
    }

    private func navigate() {
        onInteraction()
        model.navigate(agent, in: workspace)
    }

    private func toggleExpanded() {
        onInteraction()
        expandedAgentID = isExpanded ? nil : agent.id
    }

    private func copySessionID() {
        onInteraction()
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(agent.id, forType: .string)
    }

    private func revealWorkingDirectory() {
        let path = workspace.projectPath
        guard FileManager.default.fileExists(atPath: path) else {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}

extension View {
    @ViewBuilder
    fileprivate func accessibilityActionIf(
        _ condition: Bool,
        named name: String,
        _ handler: @escaping () -> Void
    ) -> some View {
        if condition {
            accessibilityAction(named: Text(verbatim: name), handler)
        } else {
            self
        }
    }
}

private enum TokenCounts {
    static func text(for agent: AgentNode) -> String {
        "\(agent.inputTokens) in · \(agent.outputTokens) out · \(agent.cacheHitTokens) cache"
    }
}

/// The sub-agent indent the design system gives `AgentRow`, repeated here for the inline detail.
private enum AgentRowMetrics {
    static let subAgentIndent: CGFloat = 16
}
