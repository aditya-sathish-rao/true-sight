import Foundation
import TrueSightCore

/// The menu bar item's glyph and the sentence VoiceOver speaks for it.
///
/// The bar shows one template glyph. Its accessibility label speaks the running agents, how many
/// need the user, and today's spend.
struct MenuBarReadout: Equatable {
    let orchestrators: Int
    let workers: Int
    /// Today's spend together with the label it earned.
    let spend: SpendFigure
    let attentionCount: Int

    var agentCount: Int { orchestrators + workers }

    /// True when an agent is stalled or waiting for the user, which is exactly what the store
    /// counts. Working, compacting, idle and done agents never light the bar.
    var needsYou: Bool { attentionCount > 0 }

    /// A different shape rather than a different colour, so the alarm survives Differentiate
    /// Without Color and the template drawing the menu bar applies to it.
    var symbolName: String {
        needsYou ? "exclamationmark.triangle.fill" : "bolt.fill"
    }

    private var showsSpend: Bool {
        TrueSightFormatting.menuBarShowsSpend(agentCount: agentCount, spend: spend)
    }

    /// "True Sight. 5 agents, 2 need you. 4 dollars 67 spent today."
    ///
    /// One sentence for the app, what needs attention and what is running, then today's spend. The
    /// glyph carries no meaning of its own to VoiceOver, so everything the bar shows is in here.
    var accessibilityLabel: String {
        let run = TrueSightFormatting.menuBarRunDescription(agentCount: agentCount, attentionCount: attentionCount)
        var sentences = [run, spendDescription].compactMap { $0 }
        sentences.insert("True Sight", at: 0)
        return sentences.joined(separator: ". ") + "."
    }

    private var spendDescription: String? {
        guard showsSpend else { return nil }
        return "\(TrueSightFormatting.spokenUSD(spend.amountUSD)) spent today"
    }
}
