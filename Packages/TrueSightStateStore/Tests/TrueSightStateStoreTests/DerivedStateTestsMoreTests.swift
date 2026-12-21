import Foundation
import Testing
import TrueSightCore

@testable import TrueSightStateStore

extension DerivedStateTests {
    @Test func providerLevelUsesTheStandardAccountNotASameProviderNamedKey() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let harness = StoreFixture.pipelines(clock: clock)

        await harness.store.apply(.loaded(StoreFixture.balance("deepseek", amount: 12.40)))
        await harness.store.apply(
            .loaded(
                AccountBalance(
                    provider: "deepseek",
                    amountUSD: 0.10,
                    lastPolledAt: StoreFixture.referenceDate,
                    accountID: "deepseek-work",
                    displayName: "DeepSeek Work"
                )
            )
        )

        let tree = await harness.store.tree
        #expect(tree.balanceLevel(forProvider: "deepseek") == .normal)
        #expect(tree.balanceLevel(forProvider: "deepseek-work") == .empty)
    }

    @Test func customBalanceThresholdsAreUsed() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let harness = StoreFixture.pipelines(
            clock: clock,
            thresholds: BalanceThresholds(lowUSD: 10, emptyUSD: 1)
        )

        await harness.store.apply(.loaded(StoreFixture.balance("deepseek", amount: 9.99)))
        await harness.store.apply(.loaded(StoreFixture.balance("openrouter", amount: 0.99)))

        let tree = await harness.store.tree
        #expect(tree.balanceLevel(forProvider: "deepseek") == .low)
        #expect(tree.balanceLevel(forProvider: "openrouter") == .empty)
    }

    @Test func anUnavailableBalanceKeepsItsRowWithoutAnAmount() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let harness = StoreFixture.pipelines(clock: clock)

        await harness.store.apply(.loaded(StoreFixture.balance("deepseek", amount: 12.40)))
        await harness.store.apply(
            .unavailable(provider: "deepseek", lastPolledAt: StoreFixture.date(60))
        )

        let tree = await harness.store.tree
        let balance = tree.balances.first
        #expect(balance?.provider == "deepseek")
        #expect(balance?.amountUSD == nil)
        #expect(balance?.lastPolledAt == StoreFixture.date(60))
        #expect(tree.balanceLevel(forProvider: "deepseek") == nil)
    }

}
