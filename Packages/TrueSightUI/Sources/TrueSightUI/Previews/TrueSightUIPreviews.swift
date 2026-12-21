import SwiftUI
import TrueSightCore

private struct PreviewRows: View {
    private let workspace = TrueSightPreviewFixtures.widgetWorkspace

    var body: some View {
        TrueSightCard {
            VStack(spacing: 0) {
                AgentRow(
                    AgentRowPresentation(
                        agent: workspace.orchestrator,
                        workspaceName: workspace.name,
                        tokensPerSecond: 68,
                        now: TrueSightPreviewFixtures.now
                    )
                )
                AgentRow(
                    AgentRowPresentation(
                        agent: workspace.workers[0],
                        workspaceName: workspace.name,
                        now: TrueSightPreviewFixtures.now,
                        kind: .subAgent(parentName: "Claude Sonnet")
                    )
                )
                AgentRow(
                    AgentRowPresentation(
                        agent: workspace.workers[1],
                        workspaceName: workspace.name,
                        now: TrueSightPreviewFixtures.now,
                        kind: .subAgent(parentName: "Claude Sonnet")
                    )
                )
            }
        }
        .frame(width: TrueSightSize.popoverWidth)
        .padding()
    }
}

private struct PreviewFuseStates: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TrueSightCard {
            VStack(alignment: .leading, spacing: TrueSightSpacing.section) {
                ForEach(TrueSightPreviewFixtures.fuseStates, id: \.0) { name, agent in
                    let presentation = FusePresentation(agent: agent, now: TrueSightPreviewFixtures.now)
                    VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
                        Text(name)
                            .font(TrueSightUIFont.sectionLabel)
                            .foregroundStyle(TrueSightInk.tertiary(for: colorScheme))
                        HStack(spacing: TrueSightSpacing.space2) {
                            Fuse(presentation)
                            Text(presentation.label)
                                .font(TrueSightUIFont.rowMeta)
                                .foregroundStyle(TrueSightInk.secondary(for: colorScheme))
                                .monospacedDigit()
                        }
                        Fuse(presentation, size: .hero)
                    }
                }
            }
        }
        .frame(width: TrueSightSize.popoverWidth)
        .padding()
    }
}

private struct PreviewTabsAndChips: View {
    @State private var tab: TrueSightTab = .agents
    @State private var filter: WorkspaceFilter = .all

    var body: some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.section) {
            PillTabs(selection: $tab)
            WorkspaceChips(workspaces: TrueSightPreviewFixtures.workspaces, selection: $filter)
        }
        .padding()
        .frame(width: TrueSightSize.popoverWidth)
    }
}

private struct PreviewCards: View {
    var body: some View {
        VStack(spacing: TrueSightSpacing.cardGap) {
            BalancesCard(balances: TrueSightFixtures.balances, now: TrueSightPreviewFixtures.now)
            TrueSightCard { TrueSightEmptyState() }
        }
        .padding()
        .frame(width: TrueSightSize.popoverWidth)
    }
}

private struct PreviewCharts: View {
    var body: some View {
        VStack(spacing: TrueSightSpacing.cardGap) {
            TrueSightCard {
                ThroughputChart(samples: TrueSightPreviewFixtures.throughput)
            }
            TrueSightCard {
                DailySpendChart(days: TrueSightFixtures.dailySpend)
            }
            TrueSightCard {
                SpendByProviderBar(shares: SpendShares.make(for: TrueSightPreviewFixtures.today))
            }
            TrueSightCard {
                VStack(alignment: .leading, spacing: TrueSightSpacing.section) {
                    TokenTotalsList(workspaces: TrueSightPreviewFixtures.workspaces)
                    ContextByAgentList(
                        workspaces: TrueSightPreviewFixtures.workspaces, now: TrueSightPreviewFixtures.now)
                }
            }
        }
        .padding()
        .frame(width: TrueSightSize.popoverWidth)
    }
}

#Preview("Agent rows, light") {
    PreviewRows()
        .preferredColorScheme(.light)
}

#Preview("Agent rows, dark") {
    PreviewRows()
        .preferredColorScheme(.dark)
}

#Preview("Agent rows, increased contrast, reduce motion") {
    PreviewRows()
        .trueSightAppearance(TrueSightAppearance(contrast: .increased, reduceMotion: true))
        .preferredColorScheme(.dark)
}

#Preview("Fuse states, light") {
    PreviewFuseStates()
        .preferredColorScheme(.light)
}

#Preview("Fuse states, dark, increased contrast") {
    PreviewFuseStates()
        .trueSightAppearance(TrueSightAppearance(contrast: .increased))
        .preferredColorScheme(.dark)
}

#Preview("Tabs and chips, dark, reduce motion") {
    PreviewTabsAndChips()
        .trueSightAppearance(TrueSightAppearance(reduceMotion: true))
        .preferredColorScheme(.dark)
}

#Preview("Tabs and chips, light") {
    PreviewTabsAndChips()
        .preferredColorScheme(.light)
}

#Preview("Balances and empty state, dark") {
    PreviewCards()
        .preferredColorScheme(.dark)
}

#Preview("Charts, light") {
    PreviewCharts()
        .preferredColorScheme(.light)
}

#Preview("Charts, dark, increased contrast") {
    PreviewCharts()
        .trueSightAppearance(TrueSightAppearance(contrast: .increased))
        .preferredColorScheme(.dark)
}
