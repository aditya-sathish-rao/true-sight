import Foundation
import Testing
import TrueSightCore

@testable import TrueSightStateStore

extension CostSourceTests {
    @Test func switchingToAnUnknownModelClearsTheStaleContextWindow() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let pipelines = StoreFixture.pipelines(clock: clock)
        let descriptor = SessionDescriptor(
            id: "pi-session",
            projectPath: StoreFixture.projectPath,
            provider: "deepseek",
            modelName: "deepseek-chat",
            maxContextWindow: 128_000,
            occurredAt: StoreFixture.date(0),
            harness: HarnessIdentity(kind: .piAgent, sessionID: "pi-session", transport: .jsonl)
        )
        await pipelines.store.apply(.sessionAppeared(descriptor))
        await pipelines.store.apply(
            .turnAppended(
                StoreFixture.turn(
                    "pi-session",
                    model: "meta/muse-ember-1.1:free",
                    input: 1_000,
                    at: 1
                )
            )
        )
        var agent = try #require(agents(in: await pipelines.store.tree).first)
        #expect(agent.maxContextWindow == 0)

        await pipelines.store.apply(
            .turnAppended(
                StoreFixture.turn("pi-session", model: "deepseek-chat", input: 1_000, at: 2)
            )
        )
        agent = try #require(agents(in: await pipelines.store.tree).first)
        #expect(agent.maxContextWindow == 128_000)

        await pipelines.store.apply(
            .workerAppeared(StoreFixture.worker("worker-1", model: "deepseek-chat", provider: "deepseek"))
        )
        await pipelines.store.apply(
            .workerAppeared(StoreFixture.worker("worker-1", model: "meta/muse-ember-1.1:free", provider: "deepseek"))
        )
        let worker = try #require(agents(in: await pipelines.store.tree).first { $0.id == "worker-1" })
        #expect(worker.maxContextWindow == 0)
    }

    @Test func theProvidersModelListReplacesASmallerBundledWindow() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let pipelines = StoreFixture.pipelines(clock: clock)
        await pipelines.store.apply(
            .workerAppeared(StoreFixture.worker("worker-1", model: "deepseek-chat", provider: "deepseek"))
        )
        let before = await pipelines.store.tree
        #expect(try #require(agents(in: before).first).maxContextWindow == 128_000)

        let catalog = ModelCatalog(
            entries: [
                ModelMetadata(
                    modelID: "deepseek-chat",
                    provider: .deepseek,
                    contextWindow: 1_048_576,
                    fetchedAt: StoreFixture.referenceDate
                )
            ],
            fetchedAt: StoreFixture.referenceDate
        )
        await pipelines.store.updateCatalog(catalog)

        let after = await pipelines.store.tree
        #expect(try #require(agents(in: after).first).maxContextWindow == 1_048_576)
    }

    @Test func aModelThatBecomesKnownIsPricedFromTheModelList() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let pipelines = StoreFixture.pipelines(clock: clock)
        await pipelines.store.apply(
            .workerAppeared(StoreFixture.worker("worker-1", model: "vendor-new-model", provider: "deepseek"))
        )
        await pipelines.store.apply(
            .usage(StoreFixture.usage("worker-1", model: "vendor-new-model", input: 1_000, at: 1))
        )
        #expect(try #require(agents(in: await pipelines.store.tree).first).costSource == nil)

        let catalog = ModelCatalog(
            entries: [
                ModelMetadata(
                    modelID: "vendor-new-model",
                    provider: .deepseek,
                    contextWindow: 300_000,
                    inputPerMillion: 1.00,
                    outputPerMillion: 2.00,
                    fetchedAt: StoreFixture.referenceDate
                )
            ],
            fetchedAt: StoreFixture.referenceDate
        )
        await pipelines.store.updateCatalog(catalog)

        let agent = try #require(agents(in: await pipelines.store.tree).first)
        #expect(agent.costSource == .estimated)
        #expect(abs(agent.estimatedCostUSD - 0.001) < 0.000_001)
        #expect(agent.maxContextWindow == 300_000)
    }

    @Test func aSnapshotCarriesNoCredentialField() throws {
        // The snapshot is the only thing the widget reads and the only file written outside the
        // app. Its schema has no place for a key, and this keeps it that way.
        let data = try JSONEncoder().encode(TrueSightFixtures.snapshot)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(Set(object.keys) == ["schemaVersion", "generatedAt", "workspaces", "balances", "dailySpend"])
        let balances = try #require(object["balances"] as? [[String: Any]])
        let allowed: Set<String> = ["provider", "amountUSD", "lastPolledAt", "kind", "usageUSD"]
        for balance in balances {
            #expect(Set(balance.keys).isSubset(of: allowed))
        }
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("sk-") == false)
    }

}
