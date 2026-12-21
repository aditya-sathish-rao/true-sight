import Foundation
import Testing
import TrueSightCore

struct SnapshotTests {
    @Test func snapshotRoundTripsThroughJSONWithVersion() throws {
        let snapshot = TrueSightFixtures.snapshot
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(TrueSightSnapshot.self, from: data)

        #expect(decoded == snapshot)
        #expect(decoded.schemaVersion == TrueSightSnapshot.currentSchemaVersion)
        #expect(decoded.schemaVersion == 1)

        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["schemaVersion"] as? Int == 1)
    }

    @Test func statusWithAssociatedValueSurvivesTheRoundTrip() throws {
        let snapshot = TrueSightFixtures.snapshot
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(TrueSightSnapshot.self, from: data)
        let stalledSince = TrueSightFixtures.referenceDate.addingTimeInterval(-380)

        #expect(decoded.workspaces[0].workers[0].status == .stalled(since: stalledSince))
        #expect(decoded.workspaces[0].workers[1].status == .waitingForYou)
    }

    @Test func snapshotStalenessBoundary() {
        let snapshot = TrueSightFixtures.snapshot
        let generatedAt = snapshot.generatedAt

        #expect(snapshot.isStale(now: generatedAt) == false)
        #expect(snapshot.isStale(now: generatedAt.addingTimeInterval(300)) == false)
        #expect(snapshot.isStale(now: generatedAt.addingTimeInterval(301)))
    }

    @Test func dailySpendTotalsPerProvider() {
        let point = DailySpendPoint(
            date: TrueSightFixtures.referenceDate,
            spendByProvider: ["anthropic": 1.0, "deepseek": 0.5]
        )

        #expect(abs(point.totalUSD - 1.5) < 0.000_001)
        #expect(point.spend(for: .anthropic) == 1.0)
        #expect(point.spend(for: .openrouter) == 0)
    }

    @Test func anUnavailableReasonSurvivesTheSnapshotRoundTrip() throws {
        let balance = AccountBalance(
            provider: "deepseek",
            amountUSD: nil,
            lastPolledAt: TrueSightFixtures.referenceDate,
            unavailableReason: BalanceUnavailableReason(.keyRejected, statusCode: 401)
        )
        let data = try JSONEncoder().encode(balance)
        let decoded = try JSONDecoder().decode(AccountBalance.self, from: data)

        #expect(decoded == balance)
        #expect(decoded.unavailableReason?.category == .keyRejected)
        #expect(decoded.unavailableReason?.statusCode == 401)
        #expect(decoded.isAvailable == false)
    }

    @Test func aSnapshotFromBeforeReasonsStillDecodes() throws {
        let legacy = """
            {
              "provider": "anthropic",
              "amountUSD": null,
              "lastPolledAt": 761000000,
              "kind": "wallet"
            }
            """
        let balance = try JSONDecoder().decode(AccountBalance.self, from: Data(legacy.utf8))

        #expect(balance.provider == "anthropic")
        #expect(balance.unavailableReason == nil)
        #expect(balance.amountUSD == nil)
    }

    @Test func everyReasonCategoryHasItsOwnPlainEnglishText() {
        let texts = BalanceUnavailableReason.Category.allCases.map { BalanceUnavailableReason($0).text }

        #expect(texts.count == Set(texts).count)
        #expect(texts.allSatisfy { $0.isEmpty == false })
        #expect(BalanceUnavailableReason(.keyRejected).text == "Key rejected")
        #expect(BalanceUnavailableReason(.unreachable).text == "Could not reach provider")
        #expect(BalanceUnavailableReason(.unexpectedResponse).text == "Unexpected response")
    }

    @Test func accountBalanceDecodesLegacyJSONAndRoundTripsMultiKeyFields() throws {
        let legacy = """
            {
              "provider": "openrouter",
              "amountUSD": 12.5,
              "lastPolledAt": 761000000,
              "kind": "wallet"
            }
            """
        let decodedLegacy = try JSONDecoder().decode(AccountBalance.self, from: Data(legacy.utf8))
        #expect(decodedLegacy.id == "openrouter")
        #expect(decodedLegacy.accountID == nil)
        #expect(decodedLegacy.displayName == nil)
        #expect(decodedLegacy.usageDailyUSD == nil)
        #expect(decodedLegacy.usageWeeklyUSD == nil)
        #expect(decodedLegacy.usageMonthlyUSD == nil)

        let multiKey = AccountBalance(
            provider: "openrouter",
            amountUSD: 8.25,
            lastPolledAt: TrueSightFixtures.referenceDate,
            kind: .keyLimit,
            usageUSD: 4.10,
            accountID: "openrouter-workers",
            displayName: "OpenRouter · Workers",
            usageDailyUSD: 0.75,
            usageWeeklyUSD: 2.50,
            usageMonthlyUSD: 4.10
        )
        let data = try JSONEncoder().encode(multiKey)
        let decoded = try JSONDecoder().decode(AccountBalance.self, from: data)
        #expect(decoded == multiKey)
        #expect(decoded.id == "openrouter-workers")
        #expect(decoded.displayName == "OpenRouter · Workers")
        #expect(decoded.usageDailyUSD == 0.75)
        #expect(decoded.usageWeeklyUSD == 2.50)
        #expect(decoded.usageMonthlyUSD == 4.10)
    }

    @Test func namedAPIKeyRoundTripsThroughJSON() throws {
        let key = NamedAPIKey(
            id: "key-1",
            provider: .openrouter,
            label: "Workers",
            keyFingerprint: "a1b2c3d4",
            softLimitUSD: 25.0
        )
        let data = try JSONEncoder().encode(key)
        let decoded = try JSONDecoder().decode(NamedAPIKey.self, from: data)

        #expect(decoded == key)
        #expect(decoded.provider == .openrouter)
        #expect(decoded.keyFingerprint == "a1b2c3d4")
        #expect(decoded.softLimitUSD == 25.0)
    }
}
