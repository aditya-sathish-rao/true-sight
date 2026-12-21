import Foundation
import TrueSightCore

/// Shared builders for the TrueSightUI tests. They reuse `TrueSightFixtures.referenceDate` so no test
/// depends on the machine's clock.
enum UITestFixtures {
    static let now = TrueSightFixtures.referenceDate

    static func agent(
        id: String = "agent",
        provider: String = "anthropic",
        modelName: String = "claude-sonnet",
        status: AgentStatus = .working,
        contextTokens: Int = 84_000,
        window: Int = 200_000,
        costSource: CostSource? = .estimated,
        lastTokenAt: Date? = nil
    ) -> AgentNode {
        AgentNode(
            id: id,
            provider: provider,
            modelName: modelName,
            status: status,
            inputTokens: 42_000,
            outputTokens: 8_800,
            cacheHitTokens: 152_000,
            currentContextTokens: contextTokens,
            maxContextWindow: window,
            estimatedCostUSD: 0.30,
            costSource: costSource,
            lastTokenAt: lastTokenAt ?? now.addingTimeInterval(-8)
        )
    }
}
