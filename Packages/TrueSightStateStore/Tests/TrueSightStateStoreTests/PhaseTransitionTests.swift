import Foundation
import Testing
import TrueSightCore

@testable import TrueSightStateStore

struct PhaseTransitionTests {
    @Test func approvalStartsAFreshStallWindowWithoutInventingTokens() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await store.record(.waitingForYou, for: "session-a", at: StoreFixture.date(10))
        clock.advance(300)
        await store.record(.working, for: "session-a", at: StoreFixture.date(300))
        let resumed = await store.tree.workspaces.first?.orchestrator
        #expect(resumed?.lastTokenAt == StoreFixture.date(0))
        #expect(resumed?.status == .working)
        clock.advance(120)
        await store.refresh()
        let stalled = await store.tree.workspaces.first?.orchestrator.status
        #expect(stalled == .stalled(since: StoreFixture.date(300)))
    }

    @Test(arguments: [true, false])
    func sameTimeTurnCannotUndoApprovalOrSuccess(endsTurn: Bool) async {
        let store = StoreFixture.pipelines(clock: TestClock(StoreFixture.referenceDate)).store
        await store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await store.record(.waitingForYou, for: "session-a", at: StoreFixture.date(10))
        await store.apply(.turnAppended(StoreFixture.turn(output: 1, at: 10, awaitsUser: endsTurn)))
        let waiting = await store.tree.workspaces.first?.orchestrator.status
        #expect(waiting == .waitingForYou)
        let outcome = RunOutcome(sessionID: "session-a", kind: .succeeded, occurredAt: StoreFixture.date(10))
        await store.apply(.runOutcome(outcome))
        await store.apply(.turnAppended(StoreFixture.turn(output: 2, at: 10, awaitsUser: endsTurn)))
        let finished = await store.tree.workspaces.first?.orchestrator.status
        #expect(finished == .finished(since: StoreFixture.date(10)))
        await store.apply(.turnAppended(StoreFixture.turn(output: 3, at: 11)))
        let resumed = await store.tree.workspaces.first?.orchestrator.status
        #expect(resumed == .working)
    }
}

extension PhaseTransitionTests {
    @Test func onlyPaneOwnedWaitingExpiresOnDisappearance() async {
        let store = StoreFixture.pipelines(clock: TestClock(StoreFixture.referenceDate)).store
        await store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await store.reconcilePane(.blocked, for: "session-a", at: StoreFixture.date(1))
        let blocked = await store.tree.workspaces.first?.orchestrator.status
        #expect(blocked == .waitingForYou)
        await store.reconcilePane(.missing, for: "session-a", at: StoreFixture.date(2))
        let missing = await store.tree.workspaces.first?.orchestrator.status
        #expect(missing == .inactive(since: StoreFixture.date(2)))
        await store.record(.waitingForYou, for: "session-a", at: StoreFixture.date(3))
        await store.reconcilePane(.missing, for: "session-a", at: StoreFixture.date(4))
        let waiting = await store.tree.workspaces.first?.orchestrator.status
        #expect(waiting == .waitingForYou)
    }

    @Test func stalePaneCannotUndoSuccess() async {
        let store = StoreFixture.pipelines(clock: TestClock(StoreFixture.referenceDate)).store
        await store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await store.record(.finished(since: StoreFixture.date(1)), for: "session-a", at: StoreFixture.date(1))
        await store.reconcilePane(.blocked, for: "session-a", at: StoreFixture.date(2))
        let status = await store.tree.workspaces.first?.orchestrator.status
        #expect(status == .finished(since: StoreFixture.date(1)))
    }
}

extension PhaseTransitionTests {
    @Test func questionAndAnswerChangeStatusWithoutChangingUsage() async {
        let store = StoreFixture.pipelines(clock: TestClock(StoreFixture.referenceDate)).store
        await store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await store.apply(.turnAppended(StoreFixture.turn(output: 7, at: 1)))
        await store.apply(.status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(1)))
        await store.reconcilePane(.idle, for: "session-a", at: StoreFixture.date(2))
        let waiting = await store.tree
        #expect(waiting.attentionCount == 1)
        await store.apply(.status(sessionID: "session-a", activity: .working, occurredAt: StoreFixture.date(3)))
        await store.apply(.status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(2)))
        let agent = await store.tree.workspaces.first?.orchestrator
        #expect(agent?.status == .working)
        #expect(agent?.lastTokenAt == StoreFixture.date(1))
        #expect(agent?.outputTokens == 7)
    }
}
