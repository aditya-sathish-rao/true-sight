import AppKit
import SwiftUI
import TrueSightCore
import TrueSightStateStore
import TrueSightUI

/// The Agents tab: workspace chips, the agent tree with expandable rows, then balances.
struct AgentsTab: View {
    let model: AppModel
    @Binding var filter: WorkspaceFilter
    @Binding var expandedAgentID: String?
    let onInteraction: () -> Void
    @State private var collapsedWorkspaces: Set<UUID> = []
    @FocusState private var focusedAgentID: String?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.trueSightAppearance) private var appearance

    private var reduceMotion: Bool {
        appearance?.reduceMotion ?? systemReduceMotion
    }

    private var contrastLevel: ColorSchemeContrast {
        appearance?.contrast ?? systemContrast
    }

    private var effectiveFilter: WorkspaceFilter {
        guard case .workspace(let id) = filter,
            model.storeModel.workspaces.contains(where: { $0.id == id })
        else { return .all }
        return filter
    }

    private var workspaces: [WorkspaceRow] {
        let rows = model.storeModel.workspaces
        guard case .workspace(let id) = effectiveFilter else { return rows }
        return rows.filter { $0.id == id }
    }

    /// The rows a keyboard user can move between, in the order they appear on screen.
    private var visibleAgentIDs: [String] {
        workspaces.flatMap { row -> [String] in
            let workspace = row.workspace
            let workers = collapsedWorkspaces.contains(workspace.id) ? [] : workspace.workers.map(\.id)
            return [workspace.orchestrator.id] + workers
        }
    }

    var body: some View {
        VStack(spacing: TrueSightSpacing.cardGap) {
            if model.storeModel.workspaces.isEmpty {
                EmptyAgentsCard(settings: model.settings)
            } else {
                treeCard
            }
            if !model.balances.isEmpty {
                BalancesCard(balances: model.balances, now: model.now)
            }
        }
    }

    private var treeCard: some View {
        TrueSightCard {
            VStack(alignment: .leading, spacing: TrueSightSpacing.space2) {
                WorkspaceChips(
                    workspaces: model.workspaces,
                    selection: Binding(
                        get: { effectiveFilter },
                        set: { filter = $0 }
                    )
                )
                ForEach(workspaces) { row in
                    workspaceSection(row)
                }
            }
        }
        .onChange(of: effectiveFilter) {
            focusedAgentID = nil
        }
    }

    private func workspaceSection(_ row: WorkspaceRow) -> some View {
        let workspace = row.workspace
        let isCollapsed = collapsedWorkspaces.contains(workspace.id)
        return VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
            workspaceHeader(row)
            AgentRowItem(
                model: model,
                workspace: workspace,
                agent: workspace.orchestrator,
                isSubAgent: false,
                expandedAgentID: $expandedAgentID,
                focusedAgentID: $focusedAgentID,
                onMoveFocus: { moveFocus(from: workspace.orchestrator.id, by: $0) },
                onInteraction: onInteraction
            )
            if !workspace.workers.isEmpty {
                workersToggle(workspace: workspace, isCollapsed: isCollapsed)
                if !isCollapsed {
                    ForEach(workspace.workers) { worker in
                        AgentRowItem(
                            model: model,
                            workspace: workspace,
                            agent: worker,
                            isSubAgent: true,
                            expandedAgentID: $expandedAgentID,
                            focusedAgentID: $focusedAgentID,
                            onMoveFocus: { moveFocus(from: worker.id, by: $0) },
                            onInteraction: onInteraction
                        )
                        .padding(.bottom, TrueSightSpacing.space1)
                    }
                }
            }
        }
        .padding(.top, TrueSightSpacing.space1)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: isCollapsed)
    }

    private func moveFocus(from id: String, by offset: Int) {
        let ids = visibleAgentIDs
        guard let index = ids.firstIndex(of: id), ids.isEmpty == false else { return }
        let nextIndex = min(max(index + offset, 0), ids.count - 1)
        guard ids[nextIndex] != id else { return }
        focusedAgentID = ids[nextIndex]
        onInteraction()
    }

    private func workersToggle(workspace: WorkspaceSession, isCollapsed: Bool) -> some View {
        let count = workspace.workers.count
        let label = count == 1 ? "1 worker" : "\(count) workers"
        return Button {
            onInteraction()
            if isCollapsed {
                collapsedWorkspaces.remove(workspace.id)
            } else {
                collapsedWorkspaces.insert(workspace.id)
                if let focusedAgentID, workspace.workers.contains(where: { $0.id == focusedAgentID }) {
                    self.focusedAgentID = workspace.orchestrator.id
                }
            }
        } label: {
            HStack(spacing: TrueSightSpacing.space1) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(TrueSightTypography.label)
                Text(label)
                    .font(TrueSightTypography.label)
                    .monospacedDigit()
            }
            .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isCollapsed ? "Show \(label)" : "Hide \(label)")
    }

    private func workspaceHeader(_ row: WorkspaceRow) -> some View {
        let workspace = row.workspace
        return VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
            HStack(spacing: TrueSightSpacing.space2) {
                Text(workspace.name)
                    .font(TrueSightTypography.title)
                    .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                    .lineLimit(1)
                if row.attentionCount > 0 {
                    HStack(spacing: TrueSightSpacing.space1) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text("\(row.attentionCount)")
                            .monospacedDigit()
                    }
                    .font(TrueSightTypography.label)
                    .foregroundStyle(TrueSightColors.caution(for: colorScheme))
                }
                Spacer(minLength: TrueSightSpacing.space2)
                Text(TrueSightFormatting.spend(workspace.spendFigure))
                    .font(TrueSightTypography.meta)
                    .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                    .monospacedDigit()
            }
            Text(workspaceSummary(for: workspace))
                .font(TrueSightTypography.meta)
                .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
                .monospacedDigit()
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(workspaceAccessibilityLabel(workspace: workspace, attention: row.attentionCount))
    }

    private func workspaceSummary(for workspace: WorkspaceSession) -> String {
        let agents = [workspace.orchestrator] + workspace.workers
        let countText = agents.count == 1 ? "1 agent" : "\(agents.count) agents"

        var orderedModels: [String] = []
        var modelCounts: [String: Int] = [:]
        for agent in agents {
            let name = AgentRowPresentation.displayName(forModel: agent.modelName)
            if modelCounts[name] == nil {
                orderedModels.append(name)
            }
            modelCounts[name, default: 0] += 1
        }
        let visibleModels = orderedModels.prefix(2).map { name -> String in
            let count = modelCounts[name] ?? 1
            return count > 1 ? "\(count)× \(name)" : name
        }
        var modelsText = visibleModels.joined(separator: " + ")
        let overflow = orderedModels.count - visibleModels.count
        if overflow > 0 {
            modelsText += " +\(overflow)"
        }

        let totalInput = agents.reduce(0) { $0 + $1.inputTokens }
        let totalCache = agents.reduce(0) { $0 + $1.cacheHitTokens }
        let cacheDenominator = totalInput + totalCache
        var parts = [countText]
        if !modelsText.isEmpty {
            parts.append(modelsText)
        }
        if cacheDenominator > 0 {
            let cachePercent = Int((Double(totalCache) / Double(cacheDenominator) * 100).rounded())
            parts.append("\(cachePercent)% cache")
        }
        return parts.joined(separator: " · ")
    }

    private func workspaceAccessibilityLabel(workspace: WorkspaceSession, attention: Int) -> String {
        let summary = workspaceSummary(for: workspace)
        let spend = TrueSightFormatting.spend(workspace.spendFigure)
        if attention > 0 {
            return "\(workspace.name). \(summary), \(attention) need you. \(spend)."
        }
        return "\(workspace.name). \(summary). \(spend)."
    }
}
