import SwiftUI
import TrueSightCore

/// Which workspaces the agent list shows. Chips only filter what is visible.
public enum WorkspaceFilter: Hashable, Sendable, Identifiable {
    case all
    case workspace(UUID)

    public var id: String {
        switch self {
        case .all: "all"
        case .workspace(let id): id.uuidString
        }
    }
}

/// One workspace chip and the count it carries.
public struct WorkspaceChip: Identifiable, Sendable, Equatable {
    public let filter: WorkspaceFilter
    public let title: String
    public let agentCount: Int

    public var id: String { filter.id }

    public var countText: String {
        agentCount == 1 ? "1 agent" : "\(agentCount) agents"
    }

    public var titleWithCount: String {
        "\(title) \(agentCount)"
    }

    /// The count is part of the accessible name: "true-sight, 3 agents".
    public var accessibilityLabel: String {
        "\(title), \(countText)"
    }

    /// "All" first, then one chip per workspace in the order the store supplies them.
    /// A workspace counts its orchestrator and every sub-agent.
    public static func make(for workspaces: [WorkspaceSession]) -> [WorkspaceChip] {
        let all = WorkspaceChip(
            filter: .all,
            title: "All",
            agentCount: workspaces.reduce(0) { $0 + 1 + $1.workers.count }
        )
        let chips = workspaces.map { workspace in
            WorkspaceChip(
                filter: .workspace(workspace.id),
                title: workspace.name,
                agentCount: 1 + workspace.workers.count
            )
        }
        return [all] + chips
    }
}

/// The chip the minimal filter control shows for a selection: the matching chip, or "All" when
/// the selected workspace is gone, so the control never names a workspace that is not listed.
extension Array where Element == WorkspaceChip {
    func current(for selection: WorkspaceFilter) -> WorkspaceChip {
        first { $0.filter == selection }
            ?? first { $0.filter == .all }
            ?? WorkspaceChip(filter: .all, title: "All", agentCount: 0)
    }
}

/// The filter above the agent tree: one chip naming the current filter, with a funnel icon that
/// opens the workspace list. One chip keeps the row to a single line however many workspaces
/// there are; the menu carries the rest.
public struct WorkspaceChips: View {
    private let chips: [WorkspaceChip]
    @Binding private var selection: WorkspaceFilter
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast {
        TrueSightAccessibility.contrast(appearance, system: systemContrast)
    }

    public init(workspaces: [WorkspaceSession], selection: Binding<WorkspaceFilter>) {
        chips = WorkspaceChip.make(for: workspaces)
        _selection = selection
    }

    @State private var showFilter = false

    public var body: some View {
        let current = chips.current(for: selection)
        Button {
            showFilter = true
        } label: {
            HStack(spacing: TrueSightSpacing.space1) {
                Text(current.title)
                Text("\(current.agentCount)")
                    .monospacedDigit()
                Image(systemName: "line.3.horizontal.decrease")
                    .accessibilityHidden(true)
            }
            .font(TrueSightUIFont.chipLabel)
            .foregroundStyle(TrueSightColors.card(for: colorScheme))
            .lineLimit(1)
            .padding(.horizontal, TrueSightUIStyle.chipHorizontalPadding)
            .frame(height: TrueSightSize.chipHeight)
            .background(TrueSightInk.primary(for: colorScheme), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Workspace filter, \(current.accessibilityLabel)")
        .accessibilityHint("Choose a workspace")
        .popover(isPresented: $showFilter) {
            VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
                ForEach(chips) { chip in
                    Button {
                        selection = chip.filter
                        showFilter = false
                    } label: {
                        HStack(spacing: TrueSightSpacing.space1) {
                            if chip.filter == selection {
                                Image(systemName: "checkmark")
                                    .accessibilityHidden(true)
                            } else {
                                Color.clear
                                    .frame(width: 13, height: 13)
                                    .accessibilityHidden(true)
                            }
                            Text(chip.titleWithCount)
                                .font(TrueSightUIFont.chipLabel)
                                .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                        }
                        .padding(.horizontal, TrueSightSpacing.space1)
                        .padding(.vertical, TrueSightSpacing.space1)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(chip.accessibilityLabel)
                    .accessibilityAddTraits(chip.filter == selection ? [.isSelected] : [])
                }
            }
            .padding(TrueSightSpacing.space1)
            .frame(minWidth: 180, alignment: .leading)
        }
    }

}
