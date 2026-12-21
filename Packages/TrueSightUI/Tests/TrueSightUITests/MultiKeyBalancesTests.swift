import Foundation
import Testing
import TrueSightCore

@testable import TrueSightUI

struct MultiKeyBalancesTests {
    @Test func customDisplayNameOverridesProviderNameAndVoiceOverLabel() {
        let presentation = BalancePresentation(
            balance: AccountBalance(
                provider: "openrouter",
                amountUSD: 15.00,
                lastPolledAt: UITestFixtures.now,
                kind: .keyLimit,
                accountID: "key-workers",
                displayName: "OpenRouter · Workers"
            )
        )

        #expect(presentation.providerName == "OpenRouter · Workers")
        #expect(presentation.usageBreakdownText == nil)
        #expect(presentation.accessibilityLabel == "OpenRouter · Workers, key cap $15.00")
    }

    @Test func usageBreakdownFormatsAllSegmentsAndUpdatesVoiceOverLabel() {
        let presentation = BalancePresentation(
            balance: AccountBalance(
                provider: "openrouter",
                amountUSD: 18.50,
                lastPolledAt: UITestFixtures.now,
                kind: .keyLimit,
                usageUSD: 24.10,
                accountID: "key-workers",
                displayName: "OpenRouter · Workers",
                usageDailyUSD: 1.20,
                usageWeeklyUSD: 8.40,
                usageMonthlyUSD: 24.10
            )
        )

        #expect(presentation.usageBreakdownText == "$1.20 today · $8.40 wk · $24.10 mo")
        #expect(
            presentation.accessibilityLabel
                == "OpenRouter · Workers, key cap $18.50, used $24.10, $1.20 today, $8.40 this week, $24.10 this month"
        )
    }

    @Test func usageBreakdownOmitsNilSegmentsCleanly() {
        let presentation = BalancePresentation(
            balance: AccountBalance(
                provider: "openrouter",
                amountUSD: nil,
                lastPolledAt: UITestFixtures.now,
                kind: .keyLimit,
                accountID: "key-main",
                displayName: "OpenRouter · Main",
                usageDailyUSD: 1.20,
                usageWeeklyUSD: nil,
                usageMonthlyUSD: 24.10
            )
        )

        #expect(presentation.usageBreakdownText == "$1.20 today · $24.10 mo")
        #expect(
            presentation.accessibilityLabel
                == "OpenRouter · Main, no key limit set, $1.20 today, $24.10 this month"
        )
    }
}
