import Foundation
import TrueSightCore
import WidgetKit

/// What one widget reload carries: the snapshot as written, or nothing when the file is missing or
/// unreadable, which draws the placeholder.
struct TrueSightEntry: TimelineEntry {
    let date: Date
    let snapshot: TrueSightSnapshot?
    let filter: WidgetWorkspaceFilter

    static func placeholder(now: Date = .now) -> TrueSightEntry {
        TrueSightEntry(date: now, snapshot: nil, filter: .all)
    }
}

struct TrueSightTimelineProvider: AppIntentTimelineProvider {
    /// A widget with no data asks for a new timeline at the same cadence a snapshot goes stale, so
    /// the freshness caption and any missed app reload still land within the system budget.
    static let refreshInterval: TimeInterval = 300

    func placeholder(in context: Context) -> TrueSightEntry {
        .placeholder()
    }

    func snapshot(for configuration: TrueSightWidgetConfigurationIntent, in context: Context) async -> TrueSightEntry {
        guard !context.isPreview else { return placeholder(in: context) }
        return entry(for: configuration)
    }

    func timeline(
        for configuration: TrueSightWidgetConfigurationIntent,
        in context: Context
    ) async -> Timeline<TrueSightEntry> {
        let entry = entry(for: configuration)
        let next = Date.now.addingTimeInterval(Self.refreshInterval)
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func entry(for configuration: TrueSightWidgetConfigurationIntent) -> TrueSightEntry {
        let filter = WidgetWorkspaceFilter(workspaceID: configuration.workspace?.id)
        switch SnapshotStore.load(from: SnapshotLocation.fileURL()) {
        case .snapshot(let snapshot):
            return TrueSightEntry(date: .now, snapshot: snapshot, filter: filter)
        case .unavailable:
            return TrueSightEntry(date: .now, snapshot: nil, filter: filter)
        }
    }
}
