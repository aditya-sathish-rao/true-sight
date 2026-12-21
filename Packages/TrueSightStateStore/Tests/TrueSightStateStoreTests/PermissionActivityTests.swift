import Foundation
import Testing
import TrueSightCore

@testable import TrueSightStateStore

@Suite("Harness permission and activity phases")
struct PermissionActivityTests {
    private static func session(
        kind: HarnessIdentity.Kind,
        id: String = "session-a",
        at offset: TimeInterval = 0
    ) -> SessionDescriptor {
        StoreFixture.session(
            id,
            harness: HarnessIdentity(kind: kind, sessionID: id, transport: .jsonl),
            at: offset
        )
    }

    @Test(arguments: [HarnessIdentity.Kind.opencode, .copilotCLI])
    func verifiedWorkAppearsWorkingWithoutAMeteredTurn(kind: HarnessIdentity.Kind) async {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(Self.session(kind: kind, at: 0)))
        await store.apply(
            .status(sessionID: "session-a", activity: .working, occurredAt: StoreFixture.date(1))
        )

        let tree = await store.tree
        let agent = tree.workspaces.first?.orchestrator
        #expect(agent?.status == .working)
        #expect(agent?.inputTokens == 0)
        #expect(agent?.outputTokens == 0)
        #expect(tree.attentionCount == 0)
    }

    @Test(arguments: [HarnessIdentity.Kind.opencode, .copilotCLI])
    func confirmedPermissionWaitsAndDuplicateStatusDoesNotRepublish(kind: HarnessIdentity.Kind) async {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(Self.session(kind: kind, at: 0)))
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(10))
        )
        let waiting = await store.tree
        #expect(waiting.workspaces.first?.orchestrator.status == .waitingForYou)
        #expect(waiting.attentionCount == 1)

        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(11))
        )
        let duplicate = await store.tree
        #expect(duplicate == waiting)
        #expect(duplicate.attentionCount == 1)
    }

    @Test(arguments: [HarnessIdentity.Kind.opencode, .copilotCLI])
    func laterUsageTurnNeverOverwritesWaiting(kind: HarnessIdentity.Kind) async {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(Self.session(kind: kind, at: 0)))
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(10))
        )
        await store.apply(.turnAppended(StoreFixture.turn(output: 50, at: 20, awaitsUser: true)))

        var tree = await store.tree
        var agent = tree.workspaces.first?.orchestrator
        #expect(agent?.status == .waitingForYou)
        #expect(agent?.outputTokens == 50)
        #expect(agent?.lastTokenAt == StoreFixture.date(20))
        #expect(tree.attentionCount == 1)

        await store.apply(
            .status(sessionID: "session-a", activity: .working, occurredAt: StoreFixture.date(30))
        )
        tree = await store.tree
        agent = tree.workspaces.first?.orchestrator
        #expect(agent?.status == .working)

        clock.advance(150)
        await store.refresh()
        tree = await store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .stalled(since: StoreFixture.date(30)))
    }

    @Test func partialResolutionStaysWaitingAndLastResolutionStartsAFreshStallWindow() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(Self.session(kind: .opencode, at: 0)))
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(10))
        )
        await store.apply(.turnAppended(StoreFixture.turn(output: 10, at: 15)))
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(16))
        )
        var tree = await store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .waitingForYou)

        await store.apply(
            .status(sessionID: "session-a", activity: .working, occurredAt: StoreFixture.date(30))
        )
        tree = await store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .working)
        #expect(tree.workspaces.first?.orchestrator.lastTokenAt == StoreFixture.date(15))

        clock.advance(149)
        await store.refresh()
        #expect(await store.tree.workspaces.first?.orchestrator.status == .working)
        clock.advance(1)
        await store.refresh()
        #expect(
            await store.tree.workspaces.first?.orchestrator.status
                == .stalled(since: StoreFixture.date(30))
        )
    }

    @Test(arguments: [HarnessIdentity.Kind.opencode, .copilotCLI])
    func usageTurnPreservesWaitingUntilSameTimestampResolution(kind: HarnessIdentity.Kind) async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(Self.session(kind: kind, at: 0)))
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(10))
        )
        await store.apply(.turnAppended(StoreFixture.turn(output: 20, at: 25)))
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(25))
        )
        var tree = await store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .waitingForYou)

        await store.apply(
            .status(sessionID: "session-a", activity: .working, occurredAt: StoreFixture.date(25))
        )
        tree = await store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .working)
        #expect(tree.workspaces.first?.orchestrator.lastTokenAt == StoreFixture.date(25))
    }

    @Test(arguments: [HarnessIdentity.Kind.opencode, .copilotCLI])
    func sameTimestampResolutionLeavesWaiting(kind: HarnessIdentity.Kind) async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(Self.session(kind: kind, id: "working-session", at: 0)))
        await store.apply(.sessionAppeared(Self.session(kind: kind, id: "idle-session", at: 0)))
        await store.apply(
            .status(sessionID: "working-session", activity: .waitingForYou, occurredAt: StoreFixture.date(10))
        )
        await store.apply(
            .status(sessionID: "idle-session", activity: .waitingForYou, occurredAt: StoreFixture.date(10))
        )
        await store.apply(
            .status(sessionID: "working-session", activity: .working, occurredAt: StoreFixture.date(10))
        )
        await store.apply(
            .status(sessionID: "idle-session", activity: .idle, occurredAt: StoreFixture.date(10))
        )

        let tree = await store.tree
        let workspace = try #require(tree.workspaces.first)
        let agents = [workspace.orchestrator] + workspace.workers
        #expect(agents.first { $0.id == "working-session" }?.status == .working)
        #expect(agents.first { $0.id == "idle-session" }?.status == .idle(since: StoreFixture.date(10)))
    }

    @Test func olderOutcomeAfterNewerWaitingDoesNotFlipPhase() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(Self.session(kind: .opencode, at: 0)))
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(20))
        )
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(25))
        )
        await store.apply(
            .runOutcome(RunOutcome(sessionID: "session-a", kind: .failed, occurredAt: StoreFixture.date(22)))
        )
        let tree = await store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .waitingForYou)
    }

    @Test func olderTurnAfterNewerWaitingDoesNotTransientlyResumeWorking() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(20))
        )
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(25))
        )
        await store.apply(.turnAppended(StoreFixture.turn(output: 5, at: 22)))
        let tree = await store.tree
        #expect(tree.workspaces.first?.orchestrator.status == .waitingForYou)
    }

    @Test func idleSettlesAndOnlyWorkingStalls() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(Self.session(kind: .opencode, id: "idle-session", at: 0)))
        await store.apply(.sessionAppeared(Self.session(kind: .opencode, id: "waiting-session", at: 0)))
        await store.apply(.sessionAppeared(Self.session(kind: .opencode, id: "working-session", at: 0)))
        await store.apply(
            .status(sessionID: "idle-session", activity: .idle, occurredAt: StoreFixture.date(10))
        )
        await store.apply(
            .status(sessionID: "waiting-session", activity: .waitingForYou, occurredAt: StoreFixture.date(10))
        )

        clock.advance(1_000)
        await store.refresh()
        let tree = await store.tree
        let workspace = try #require(tree.workspaces.first)
        let agents = [workspace.orchestrator] + workspace.workers
        let idleAgent = try #require(agents.first { $0.id == "idle-session" })
        let waitingAgent = try #require(agents.first { $0.id == "waiting-session" })
        let workingAgent = try #require(agents.first { $0.id == "working-session" })
        #expect(idleAgent.status == .idle(since: StoreFixture.date(10)))
        #expect(waitingAgent.status == .waitingForYou)
        #expect(workingAgent.status == .stalled(since: StoreFixture.date(0)))
        #expect(tree.attentionCount == 2)
    }

    @Test func terminalFailureAndCancellationClearWaitingAndIgnoreOlderReplay() async throws {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(Self.session(kind: .opencode, id: "failed-session", at: 0)))
        await store.apply(.sessionAppeared(Self.session(kind: .opencode, id: "cancelled-session", at: 0)))
        await store.apply(
            .status(sessionID: "failed-session", activity: .waitingForYou, occurredAt: StoreFixture.date(10))
        )
        await store.apply(
            .status(sessionID: "cancelled-session", activity: .waitingForYou, occurredAt: StoreFixture.date(10))
        )
        await store.apply(
            .runOutcome(
                RunOutcome(sessionID: "failed-session", kind: .failed, occurredAt: StoreFixture.date(20))
            )
        )
        await store.apply(
            .runOutcome(
                RunOutcome(sessionID: "cancelled-session", kind: .cancelled, occurredAt: StoreFixture.date(20))
            )
        )
        await store.apply(
            .status(sessionID: "failed-session", activity: .waitingForYou, occurredAt: StoreFixture.date(15))
        )
        await store.apply(
            .status(sessionID: "cancelled-session", activity: .waitingForYou, occurredAt: StoreFixture.date(15))
        )

        let tree = await store.tree
        let workspace = try #require(tree.workspaces.first)
        let agents = [workspace.orchestrator] + workspace.workers
        #expect(agents.first { $0.id == "failed-session" }?.status == .failed(since: StoreFixture.date(20)))
        #expect(
            agents.first { $0.id == "cancelled-session" }?.status
                == .cancelled(since: StoreFixture.date(20))
        )
    }

    @Test func olderReplayNeverMovesNewerWaitingOrIdleBackwards() async {
        let store = StoreFixture.pipelines(clock: TestClock(StoreFixture.referenceDate)).store
        await store.apply(.sessionAppeared(Self.session(kind: .opencode, at: 0)))
        await store.apply(
            .status(sessionID: "session-a", activity: .idle, occurredAt: StoreFixture.date(30))
        )
        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(10))
        )
        await store.apply(
            .status(sessionID: "session-a", activity: .working, occurredAt: StoreFixture.date(20))
        )
        let idle = await store.tree
        #expect(idle.workspaces.first?.orchestrator.status == .idle(since: StoreFixture.date(30)))

        await store.apply(
            .status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(40))
        )
        await store.apply(
            .status(sessionID: "session-a", activity: .working, occurredAt: StoreFixture.date(35))
        )
        let waiting = await store.tree
        #expect(waiting.workspaces.first?.orchestrator.status == .waitingForYou)
    }
}
