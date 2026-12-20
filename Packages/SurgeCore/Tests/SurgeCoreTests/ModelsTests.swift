import Foundation
import SurgeCore
import Testing

struct ModelsTests {
    @Test func contextUsageRatioClampsAndHandlesZeroWindow() {
        #expect(SurgeMath.contextUsageRatio(currentContextTokens: 50, maxContextWindow: 0) == 0)
        #expect(SurgeMath.contextUsageRatio(currentContextTokens: 50, maxContextWindow: 100) == 0.5)
        #expect(SurgeMath.contextUsageRatio(currentContextTokens: 150, maxContextWindow: 100) == 1.0)
        #expect(SurgeMath.contextUsageRatio(currentContextTokens: -20, maxContextWindow: 100) == 0)
    }

    @Test func agentNodeDerivesContextLevelAndProvider() {
        let agent = AgentNode(
            id: "agent",
            provider: "DeepSeek",
            modelName: "deepseek-chat",
            status: .working,
            currentContextTokens: 96_000,
            maxContextWindow: 128_000,
            lastTokenAt: SurgeFixtures.referenceDate
        )

        #expect(agent.contextUsageRatio == 0.75)
        #expect(agent.contextLevel == .high)
        #expect(agent.providerKind == .deepseek)
    }

    @Test func workspaceTotalsAndName() {
        let workspace = SurgeFixtures.workspaces[0]

        #expect(workspace.name == "surge-widget")
        #expect(abs(workspace.totalTreeCostUSD - 0.55) < 0.000_001)
        #expect(workspace.needsYou)
    }

    @Test func statusPresentationMatchesTheDesignSystem() {
        let now = SurgeFixtures.referenceDate

        #expect(AgentStatus.working.needsYou == false)
        #expect(AgentStatus.waitingForYou.needsYou)
        #expect(AgentStatus.stalled(since: now).needsYou)
        #expect(AgentStatus.compacting.needsYou == false)
        #expect(AgentStatus.idle(since: now).needsYou == false)
        #expect(AgentStatus.finished(since: now).needsYou == false)
        #expect(AgentStatus.failed(since: now).needsYou)
        #expect(AgentStatus.cancelled(since: now).needsYou == false)
        #expect(AgentStatus.inactive(since: nil).needsYou == false)
        #expect(AgentStatus.noSignal.needsYou == false)

        #expect(AgentStatus.working.symbol == "bolt.fill")
        #expect(AgentStatus.waitingForYou.symbol == "hand.raised.fill")
        #expect(AgentStatus.stalled(since: now).symbol == "exclamationmark.triangle.fill")
        #expect(AgentStatus.compacting.symbol == "arrow.down.and.line.horizontal.and.arrow.up")
        #expect(AgentStatus.idle(since: now).symbol == "pause.fill")
        #expect(AgentStatus.finished(since: now).symbol == "checkmark.circle.fill")
        #expect(AgentStatus.failed(since: now).symbol == "xmark.octagon.fill")
        #expect(AgentStatus.cancelled(since: now).symbol == "slash.circle")
        #expect(AgentStatus.inactive(since: nil).symbol == "minus.circle")
        #expect(AgentStatus.noSignal.symbol == "bolt.slash")
    }

    @Test func legacyDoneSnapshotDecodesAsInactive() throws {
        let legacy = Data(#"{"done":{}}"#.utf8)
        let decoded = try JSONDecoder().decode(AgentStatus.self, from: legacy)
        #expect(decoded == .inactive(since: nil))
    }

    @Test func everyStatusRoundTripsThroughCodable() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let statuses: [AgentStatus] = [
            .working,
            .waitingForYou,
            .stalled(since: now),
            .compacting,
            .idle(since: now),
            .finished(since: now),
            .failed(since: now),
            .cancelled(since: now),
            .inactive(since: now),
            .inactive(since: nil),
            .noSignal,
        ]
        for status in statuses {
            let data = try JSONEncoder().encode(status)
            #expect(try JSONDecoder().decode(AgentStatus.self, from: data) == status)
        }
    }

    @Test func providerResolvesKnownIDsAndRejectsUnknownOnes() {
        #expect(Provider(providerID: "anthropic") == .anthropic)
        #expect(Provider(providerID: "DeepSeek") == .deepseek)
        #expect(Provider(providerID: "openrouter") == .openrouter)
        #expect(Provider(providerID: "openai") == .openai)
        #expect(Provider(providerID: "Google") == .google)
        #expect(Provider(providerID: "other") == .other)
        #expect(Provider(providerID: "gemini") == nil)
        #expect(Provider.openai.name == "OpenAI")
        #expect(Provider.google.name == "Google")
        #expect(Provider.other.name == "Other")
    }

    @Test func thresholdsMapRatiosAndBalances() {
        #expect(SurgeThresholds.contextLevel(forRatio: 0.699) == .normal)
        #expect(SurgeThresholds.contextLevel(forRatio: 0.70) == .high)
        #expect(SurgeThresholds.contextLevel(forRatio: 0.899) == .high)
        #expect(SurgeThresholds.contextLevel(forRatio: 0.90) == .nearLimit)
        #expect(SurgeThresholds.contextLevel(forRatio: 1.4) == .nearLimit)

        #expect(SurgeThresholds.balanceLevel(forUSD: 0.49) == .empty)
        #expect(SurgeThresholds.balanceLevel(forUSD: 0.50) == .low)
        #expect(SurgeThresholds.balanceLevel(forUSD: 4.99) == .low)
        #expect(SurgeThresholds.balanceLevel(forUSD: 5.00) == .normal)
    }

    @Test func accountBalanceExposesAvailabilityAndLevel() {
        let unavailable = AccountBalance(
            provider: "anthropic", amountUSD: nil, lastPolledAt: SurgeFixtures.referenceDate)
        let low = AccountBalance(provider: "openrouter", amountUSD: 3.20, lastPolledAt: SurgeFixtures.referenceDate)

        #expect(unavailable.isAvailable == false)
        #expect(unavailable.level == nil)
        #expect(low.isAvailable)
        #expect(low.level == .low)
        #expect(low.providerKind == .openrouter)
    }
}
