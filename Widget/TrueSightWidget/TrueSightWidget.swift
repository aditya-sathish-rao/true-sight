import SwiftUI
import TrueSightCore
import TrueSightUI
import WidgetKit

/// One widget, "True Sight", in Small, Medium and Large. It only ever reads the snapshot file the app
/// writes: no pipeline, no state store, no networking.
struct TrueSightWidget: Widget {
    let kind = "TrueSightWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: TrueSightWidgetConfigurationIntent.self,
            provider: TrueSightTimelineProvider()
        ) { entry in
            TrueSightWidgetView(entry: entry)
        }
        .configurationDisplayName("True Sight")
        .description(
            "See which coding agents and sub-agents are working, waiting for you, or stalled, "
                + "plus today's spend and account balances."
        )
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
