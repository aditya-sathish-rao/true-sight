import Foundation
import Testing
import TrueSightCore

@testable import TrueSightStateStore

@Suite("Agent outcomes and native identity")
struct AgentOutcomeTests {
    @Test func hostSuccessBecomesFinishedAndIsNotAttention() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let harness = StoreFixture.pipelines(clock: clock)
        await harness.store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await harness.store.apply(
            .runOutcome(
                RunOutcome(sessionID: "session-a", kind: .succeeded, occurredAt: StoreFixture.date(10))
            )
        )

        let tree = await harness.store.tree
        let orchestrator = tree.workspaces.first?.orchestrator
        #expect(orchestrator?.status == .finished(since: StoreFixture.date(10)))
        #expect(orchestrator?.status.needsYou == false)
        #expect(tree.workspaces.first?.needsYou == false)
    }

    @Test func hostFailureNeedsYouAndCancellationDoesNot() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let harness = StoreFixture.pipelines(clock: clock)
        await harness.store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await harness.store.apply(
            .runOutcome(RunOutcome(sessionID: "session-a", kind: .failed, occurredAt: StoreFixture.date(10)))
        )

        var tree = await harness.store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .failed(since: StoreFixture.date(10)))
        #expect(tree.workspaces.first?.needsYou == true)

        await harness.store.apply(
            .runOutcome(RunOutcome(sessionID: "session-a", kind: .cancelled, occurredAt: StoreFixture.date(20)))
        )
        tree = await harness.store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .cancelled(since: StoreFixture.date(20)))
        #expect(tree.workspaces.first?.needsYou == false)
    }

    @Test func olderOutcomeCannotReverseANewerDecision() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let harness = StoreFixture.pipelines(clock: clock)
        await harness.store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await harness.store.apply(
            .runOutcome(RunOutcome(sessionID: "session-a", kind: .succeeded, occurredAt: StoreFixture.date(20)))
        )
        await harness.store.apply(
            .runOutcome(RunOutcome(sessionID: "session-a", kind: .failed, occurredAt: StoreFixture.date(10)))
        )

        let tree = await harness.store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .finished(since: StoreFixture.date(20)))
    }

    @Test func finishedExpiresAfterTenMinutes() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let harness = StoreFixture.pipelines(clock: clock)
        await harness.store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await harness.store.apply(
            .runOutcome(RunOutcome(sessionID: "session-a", kind: .succeeded, occurredAt: StoreFixture.date(10)))
        )

        clock.advance(609)
        await harness.store.refresh()
        var tree = await harness.store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .finished(since: StoreFixture.date(10)))

        clock.advance(2)
        await harness.store.refresh()
        tree = await harness.store.tree
        #expect(tree.workspaces.isEmpty)
    }

    @Test func nativeSessionAndParentAreCarriedToTheTree() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let harness = StoreFixture.pipelines(clock: clock)
        let reference = NativeSessionReference(
            host: .codexDesktop,
            kind: .id,
            value: "0196a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b"
        )
        let descriptor = SessionDescriptor(
            id: "child",
            projectPath: StoreFixture.projectPath,
            provider: "openai",
            modelName: "gpt-5-codex",
            maxContextWindow: 400_000,
            occurredAt: StoreFixture.date(0),
            harness: HarnessIdentity(
                kind: .codex,
                version: "0.179.0",
                sessionID: "child",
                transport: .jsonl
            ),
            parentSessionID: "session-a",
            nativeSession: reference
        )
        await harness.store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await harness.store.apply(.sessionAppeared(descriptor))

        let tree = await harness.store.tree
        let worker = tree.workspaces.first?.workers.first { $0.id == "child" }
        #expect(worker?.nativeSession == reference)
        #expect(worker?.parentSessionID == "session-a")
    }
}
