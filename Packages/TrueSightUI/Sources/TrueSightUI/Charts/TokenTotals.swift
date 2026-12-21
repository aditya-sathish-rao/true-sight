import SwiftUI
import TrueSightCore

/// Token totals for one agent, summed from the counters the pipelines publish.
public struct AgentTokenTotals: Identifiable, Sendable, Equatable {
    public let id: String
    public let modelName: String
    public let provider: Provider
    public let isSubAgent: Bool
    public let inputTokens: Int
    public let outputTokens: Int
    public let cacheHitTokens: Int

    public init(agent: AgentNode, isSubAgent: Bool) {
        id = agent.id
        modelName = AgentRowPresentation.displayName(forModel: agent.modelName)
        provider = agent.providerKind
        self.isSubAgent = isSubAgent
        inputTokens = agent.inputTokens
        outputTokens = agent.outputTokens
        cacheHitTokens = agent.cacheHitTokens
    }

    /// Every orchestrator and sub-agent in workspace order, each sub-agent after its agent.
    public static func make(for workspaces: [WorkspaceSession]) -> [AgentTokenTotals] {
        workspaces.flatMap { workspace in
            [AgentTokenTotals(agent: workspace.orchestrator, isSubAgent: false)]
                + workspace.workers.map { AgentTokenTotals(agent: $0, isSubAgent: true) }
        }
    }
}

/// Combined token totals for one workspace / swarm, with its orchestrator and workers.
public struct WorkspaceTokenTotals: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let name: String
    public let orchestrator: AgentTokenTotals
    public let workers: [AgentTokenTotals]
    public let inputTokens: Int
    public let outputTokens: Int
    public let cacheHitTokens: Int

    public init(workspace: WorkspaceSession) {
        id = workspace.id
        name = workspace.name
        let orchestrator = AgentTokenTotals(agent: workspace.orchestrator, isSubAgent: false)
        let workers = workspace.workers.map { AgentTokenTotals(agent: $0, isSubAgent: true) }
        self.orchestrator = orchestrator
        self.workers = workers
        let all = [orchestrator] + workers
        inputTokens = all.reduce(0) { $0 + $1.inputTokens }
        outputTokens = all.reduce(0) { $0 + $1.outputTokens }
        cacheHitTokens = all.reduce(0) { $0 + $1.cacheHitTokens }
    }

    public var cacheHitPercent: Int {
        let denominator = inputTokens + cacheHitTokens
        guard denominator > 0 else { return 0 }
        return Int((Double(cacheHitTokens) / Double(denominator) * 100).rounded())
    }

    public var summaryText: String {
        let input = TokenCountFormat.text(inputTokens)
        let output = TokenCountFormat.text(outputTokens)
        return "\(input) in · \(output) out · \(cacheHitPercent)% cache"
    }

    public static func make(for workspaces: [WorkspaceSession]) -> [WorkspaceTokenTotals] {
        workspaces.map(WorkspaceTokenTotals.init(workspace:))
    }
}

/// Token counts read the same on every machine: 152,000 is "152K", never a locale-specific lakh.
public enum TokenCountFormat {
    private static let locale = Locale(identifier: "en_US")

    public static func text(_ value: Int) -> String {
        max(value, 0).formatted(.number.notation(.compactName).locale(locale))
    }
}

/// Token totals grouped by swarm/workspace, with collapsible per-agent breakdown when workers exist.
public struct TokenTotalsList: View {
    private let workspaceTotals: [WorkspaceTokenTotals]
    private let flatTotals: [AgentTokenTotals]
    @State private var expandedWorkspaces: Set<UUID> = []
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var contrastLevel: ColorSchemeContrast {
        TrueSightAccessibility.contrast(appearance, system: systemContrast)
    }

    public init(workspaces: [WorkspaceSession]) {
        workspaceTotals = WorkspaceTokenTotals.make(for: workspaces)
        flatTotals = []
    }

    public init(totals: [AgentTokenTotals]) {
        workspaceTotals = []
        flatTotals = totals
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.space2) {
            TrueSightSectionLabel("Token totals")
            if workspaceTotals.isEmpty && !flatTotals.isEmpty {
                header
                ForEach(flatTotals) { total in
                    row(total)
                }
            } else {
                ForEach(workspaceTotals) { workspace in
                    workspaceSection(workspace)
                }
            }
        }
    }

    private func workspaceSection(_ workspace: WorkspaceTokenTotals) -> some View {
        let isExpanded = expandedWorkspaces.contains(workspace.id)
        return VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
            HStack(spacing: TrueSightSpacing.space2) {
                Text(workspace.name)
                    .font(TrueSightUIFont.rowName)
                    .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                    .lineLimit(1)
                Spacer(minLength: TrueSightSpacing.space2)
                Text(workspace.summaryText)
                    .font(TrueSightUIFont.rowMeta)
                    .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(workspaceAccessibilityLabel(workspace))

            if !workspace.workers.isEmpty {
                workersToggle(workspace: workspace, isExpanded: isExpanded)
                if isExpanded {
                    header
                    row(workspace.orchestrator)
                    ForEach(workspace.workers) { worker in
                        row(worker)
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: isExpanded)
    }

    private func workersToggle(workspace: WorkspaceTokenTotals, isExpanded: Bool) -> some View {
        let count = workspace.workers.count
        let label = count == 1 ? "1 worker" : "\(count) workers"
        return Button {
            if isExpanded {
                expandedWorkspaces.remove(workspace.id)
            } else {
                expandedWorkspaces.insert(workspace.id)
            }
        } label: {
            HStack(spacing: TrueSightSpacing.space1) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(TrueSightUIFont.sectionLabel)
                Text(label)
                    .font(TrueSightUIFont.sectionLabel)
                    .monospacedDigit()
            }
            .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isExpanded ? "Hide \(label)" : "Show \(label)")
    }

    private var header: some View {
        HStack(spacing: TrueSightSpacing.space2) {
            Spacer(minLength: 0)
            ForEach(columns, id: \.self) { column in
                Text(column)
                    .font(TrueSightUIFont.sectionLabel)
                    .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
                    .frame(width: TrueSightUIStyle.tokenColumnWidth, alignment: .trailing)
            }
        }
        .accessibilityHidden(true)
    }

    private func row(_ total: AgentTokenTotals) -> some View {
        HStack(spacing: TrueSightSpacing.space2) {
            HStack(spacing: TrueSightSpacing.space1) {
                ProviderDot(provider: total.provider)
                Text(total.modelName)
                    .font(TrueSightUIFont.rowName)
                    .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                    .lineLimit(1)
            }
            .padding(.leading, total.isSubAgent ? TrueSightUIStyle.subAgentIndent : 0)
            Spacer(minLength: TrueSightSpacing.space2)
            count(total.inputTokens)
            count(total.outputTokens)
            count(total.cacheHitTokens)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(total))
    }

    private func count(_ value: Int) -> some View {
        Text(TokenCountFormat.text(value))
            .font(TrueSightUIFont.rowMeta)
            .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
            .monospacedDigit()
            .frame(width: TrueSightUIStyle.tokenColumnWidth, alignment: .trailing)
    }

    private var columns: [String] { ["In", "Out", "Cache"] }

    private func accessibilityLabel(_ total: AgentTokenTotals) -> String {
        "\(total.modelName), \(total.inputTokens) input tokens, \(total.outputTokens) output tokens, "
            + "\(total.cacheHitTokens) cache hit tokens"
    }

    private func workspaceAccessibilityLabel(_ workspace: WorkspaceTokenTotals) -> String {
        "\(workspace.name), \(workspace.inputTokens) input tokens, \(workspace.outputTokens) output tokens, "
            + "\(workspace.cacheHitPercent) percent cache hit"
    }
}
