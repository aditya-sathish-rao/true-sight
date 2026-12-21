import Foundation
import Testing
import TrueSightCore

@testable import TrueSightStateStore

@Suite("Multi-key balances on the tree")
struct StoreMultiKeyBalanceTests {
    @Test func multipleBalancesForSameProviderWithDistinctAccountIDsCoexist() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let pipelines = StoreFixture.pipelines(clock: clock)

        let workersBalance = AccountBalance(
            provider: "openrouter",
            amountUSD: 14.50,
            lastPolledAt: StoreFixture.referenceDate,
            kind: .keyLimit,
            usageUSD: 5.50,
            accountID: "or-workers",
            displayName: "OpenRouter · Workers",
            usageDailyUSD: 1.20,
            usageWeeklyUSD: 3.40,
            usageMonthlyUSD: 5.50
        )
        let mainBalance = AccountBalance(
            provider: "openrouter",
            amountUSD: 42.00,
            lastPolledAt: StoreFixture.referenceDate,
            kind: .keyLimit,
            usageUSD: 8.00,
            accountID: "or-main",
            displayName: "OpenRouter · Main"
        )

        await pipelines.store.apply(.loaded(workersBalance))
        await pipelines.store.apply(.loaded(mainBalance))

        let balances = await pipelines.store.tree.balances
        let openRouterRows = balances.filter { $0.provider == "openrouter" }
        #expect(openRouterRows.count == 2)
        #expect(Set(openRouterRows.map(\.id)) == ["or-workers", "or-main"])

        let workersRow = try #require(openRouterRows.first { $0.id == "or-workers" })
        #expect(workersRow.amountUSD == 14.50)
        #expect(workersRow.displayName == "OpenRouter · Workers")
        #expect(workersRow.usageDailyUSD == 1.20)

        let mainRow = try #require(openRouterRows.first { $0.id == "or-main" })
        #expect(mainRow.amountUSD == 42.00)
        #expect(mainRow.displayName == "OpenRouter · Main")

        // Updating one key leaves the other key's balance untouched.
        let updatedWorkers = AccountBalance(
            provider: "openrouter",
            amountUSD: 12.00,
            lastPolledAt: StoreFixture.referenceDate.addingTimeInterval(60),
            kind: .keyLimit,
            usageUSD: 8.00,
            accountID: "or-workers",
            displayName: "OpenRouter · Workers"
        )
        await pipelines.store.apply(.loaded(updatedWorkers))

        let refreshed = await pipelines.store.tree.balances.filter { $0.provider == "openrouter" }
        #expect(refreshed.count == 2)
        #expect(refreshed.first { $0.id == "or-workers" }?.amountUSD == 12.00)
        #expect(refreshed.first { $0.id == "or-main" }?.amountUSD == 42.00)
    }
}
