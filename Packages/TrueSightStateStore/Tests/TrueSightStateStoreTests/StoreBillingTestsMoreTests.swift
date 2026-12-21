import Foundation
import Testing
import TrueSightCore

@testable import TrueSightStateStore

extension StoreBillingTests {
    @Test func firstCumulativeHarnessTotalForResumedAgentIsOnlyABaseline() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let pipelines = StoreFixture.pipelines(clock: clock)
        let descriptor = SessionDescriptor(
            id: "resumed",
            projectPath: StoreFixture.projectPath,
            provider: "anthropic",
            modelName: "claude-sonnet",
            maxContextWindow: 200_000,
            occurredAt: StoreFixture.date(0),
            harness: HarnessIdentity(kind: .claudeCode, sessionID: "resumed", transport: .jsonl),
            countsFromStart: false
        )
        await pipelines.store.apply(.sessionAppeared(descriptor))
        await pipelines.store.apply(
            .turnAppended(
                StoreFixture.turn(
                    "resumed",
                    input: 1_000,
                    output: 100,
                    at: 1,
                    harnessReportedCostUSD: 0.50
                )
            )
        )

        var node = try #require(agent("resumed", in: await pipelines.store.tree))
        #expect(node.costSource == .estimated)
        #expect(abs(node.estimatedCostUSD - 0.0045) < 0.000_001)

        await pipelines.store.apply(
            .turnAppended(
                StoreFixture.turn("resumed", at: 2, harnessReportedCostUSD: 0.55)
            )
        )
        node = try #require(agent("resumed", in: await pipelines.store.tree))
        #expect(abs(node.estimatedCostUSD - 0.0545) < 0.000_001)
    }

    @Test func duplicateKeyFingerprintStaysAmbiguousInsteadOfStandardAccount() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let fingerprint = "abcdef0123456789"
        let billing = BillingConfiguration(
            accounts: BillingAccount.standard + [
                BillingAccount(
                    id: "deepseek-a",
                    family: .deepseek,
                    credentialRef: "deepseek-a",
                    authority: .balanceDerived,
                    keyFingerprint: fingerprint
                ),
                BillingAccount(
                    id: "deepseek-b",
                    family: .deepseek,
                    credentialRef: "deepseek-b",
                    authority: .balanceDerived,
                    keyFingerprint: fingerprint
                ),
            ]
        )
        let pipelines = StoreFixture.pipelines(clock: clock, billing: billing)
        let descriptor = WorkerDescriptor(
            id: "worker-1",
            provider: "deepseek",
            modelName: "deepseek-chat",
            projectPath: StoreFixture.projectPath,
            parentSessionID: nil,
            occurredAt: StoreFixture.date(0),
            keyFingerprint: fingerprint
        )

        await pipelines.store.apply(.workerAppeared(descriptor))
        var node = try #require(agent("worker-1", in: await pipelines.store.tree))
        #expect(node.billingAccount == nil)

        await pipelines.store.apply(
            .usage(
                ProxyUsage(
                    workerID: "worker-1",
                    provider: "deepseek",
                    modelName: "deepseek-chat",
                    inputTokens: 1_000,
                    outputTokens: 100,
                    cacheHitTokens: 0,
                    currentContextTokens: 1_000,
                    occurredAt: StoreFixture.date(1),
                    keyFingerprint: fingerprint
                )
            )
        )
        node = try #require(agent("worker-1", in: await pipelines.store.tree))
        #expect(node.billingAccount == nil)
    }

    @Test func reappearingSessionAndWorkerReResolveAttributionOnModelSwitch() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let pipelines = StoreFixture.pipelines(clock: clock)

        await pipelines.store.apply(
            .sessionAppeared(
                StoreFixture.session("session-a", model: "deepseek-chat", provider: "deepseek", at: 0)
            )
        )
        var session = try #require(agent("session-a", in: await pipelines.store.tree))
        #expect(session.billingAccount?.id == "deepseek")

        await pipelines.store.apply(
            .sessionAppeared(
                StoreFixture.session("session-a", model: "claude-sonnet", provider: "anthropic", at: 700)
            )
        )
        session = try #require(agent("session-a", in: await pipelines.store.tree))
        #expect(session.billingAccount?.id == "anthropic")
        #expect(session.provider == "anthropic")

        await pipelines.store.apply(
            .workerAppeared(
                StoreFixture.worker("worker-1", model: "deepseek-chat", provider: "deepseek", parent: nil)
            )
        )
        var worker = try #require(agent("worker-1", in: await pipelines.store.tree))
        #expect(worker.billingAccount?.id == "deepseek")

        await pipelines.store.apply(
            .workerAppeared(
                StoreFixture.worker(
                    "worker-1",
                    model: "claude-sonnet",
                    provider: "anthropic",
                    parent: nil,
                    at: 1
                )
            )
        )
        worker = try #require(agent("worker-1", in: await pipelines.store.tree))
        #expect(worker.billingAccount?.id == "anthropic")
        #expect(worker.provider == "anthropic")
    }

    @Test func aProxyUsageModelSwitchReattributesBeforeBookingThatUsage() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let pipelines = StoreFixture.pipelines(clock: clock)

        await pipelines.store.apply(
            .workerAppeared(StoreFixture.worker("worker-1", model: "deepseek-chat", provider: "deepseek"))
        )
        var node = try #require(agent("worker-1", in: await pipelines.store.tree))
        #expect(node.billingAccount?.id == "deepseek")

        await pipelines.store.apply(
            .usage(
                StoreFixture.usage(
                    "worker-1",
                    model: "claude-sonnet",
                    provider: "openrouter",
                    input: 1_000,
                    output: 100,
                    at: 1
                )
            )
        )
        node = try #require(agent("worker-1", in: await pipelines.store.tree))
        #expect(node.billingAccount?.id == "anthropic")
        #expect(node.provider == "anthropic")
        #expect(node.costSource == .estimated)

        await pipelines.store.apply(
            .usage(
                StoreFixture.usage(
                    "worker-1",
                    model: "deepseek-chat",
                    provider: "deepseek",
                    input: 500,
                    output: 50,
                    at: 2
                )
            )
        )
        node = try #require(agent("worker-1", in: await pipelines.store.tree))
        #expect(node.billingAccount?.id == "deepseek")
        #expect(node.provider == "deepseek")
    }

    @Test func aNamedKeyFingerprintAttributesProxyWorkersAndUsage() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let named = BillingAccount(
            id: "deepseek-work",
            family: .deepseek,
            credentialRef: "deepseek-work",
            authority: .balanceDerived,
            keyFingerprint: "abcdef0123456789"
        )
        let billing = BillingConfiguration(accounts: BillingAccount.standard + [named])
        let pipelines = StoreFixture.pipelines(clock: clock, billing: billing)

        let descriptor = WorkerDescriptor(
            id: "worker-1",
            provider: "deepseek",
            modelName: "deepseek-chat",
            projectPath: StoreFixture.projectPath,
            parentSessionID: nil,
            occurredAt: StoreFixture.date(0),
            keyFingerprint: "abcdef0123456789"
        )
        await pipelines.store.apply(.workerAppeared(descriptor))
        var node = try #require(agent("worker-1", in: await pipelines.store.tree))
        #expect(node.billingAccount?.id == "deepseek-work")

        let usage = ProxyUsage(
            workerID: "worker-1",
            provider: "deepseek",
            modelName: "deepseek-chat",
            inputTokens: 1_000,
            outputTokens: 100,
            cacheHitTokens: 0,
            currentContextTokens: 1_000,
            occurredAt: StoreFixture.date(1),
            keyFingerprint: "abcdef0123456789"
        )
        await pipelines.store.apply(.usage(usage))
        node = try #require(agent("worker-1", in: await pipelines.store.tree))
        #expect(node.billingAccount?.id == "deepseek-work")
    }

    @Test func aUsageFingerprintAttributesAWorkerThatArrivedWithoutOne() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let named = BillingAccount(
            id: "openrouter-workers",
            family: .openrouter,
            credentialRef: "openrouter-workers",
            authority: .providerReported,
            keyFingerprint: "fedcba9876543210"
        )
        let pipelines = StoreFixture.pipelines(
            clock: clock,
            billing: BillingConfiguration(accounts: BillingAccount.standard + [named])
        )

        await pipelines.store.apply(
            .workerAppeared(
                StoreFixture.worker("worker-1", model: "deepseek-chat", provider: "deepseek")
            )
        )
        await pipelines.store.apply(
            .usage(
                ProxyUsage(
                    workerID: "worker-1",
                    provider: "deepseek",
                    modelName: "deepseek-chat",
                    inputTokens: 500,
                    outputTokens: 50,
                    cacheHitTokens: 0,
                    currentContextTokens: 500,
                    occurredAt: StoreFixture.date(1),
                    keyFingerprint: "fedcba9876543210"
                )
            )
        )

        let node = try #require(agent("worker-1", in: await pipelines.store.tree))
        #expect(node.billingAccount?.id == "openrouter-workers")
    }

    @Test func changingTheBindingReResolvesTheSessionsAlreadyOnScreen() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let pipelines = StoreFixture.pipelines(clock: clock)

        await pipelines.store.apply(.sessionAppeared(StoreFixture.session("session-a", model: "claude-sonnet")))
        #expect(try #require(agent("session-a", in: await pipelines.store.tree)).billingAccount?.id == "anthropic")

        await pipelines.store.updateBilling(routerBoundConfiguration())

        #expect(try #require(agent("session-a", in: await pipelines.store.tree)).billingAccount?.id == "openrouter")
    }

}
