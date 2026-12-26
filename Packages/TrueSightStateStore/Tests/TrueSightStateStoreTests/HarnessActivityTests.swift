import Foundation
import Testing
import TrueSightCore

@testable import TrueSightStateStore

struct HarnessActivityTests {
    @Test func explicitIdleMovesToIdleWithoutInventingTokensOrFinishing() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await store.apply(.status(sessionID: "session-a", activity: .working, occurredAt: StoreFixture.date(1)))
        await store.apply(.status(sessionID: "session-a", activity: .idle, occurredAt: StoreFixture.date(2)))
        let idle = await store.tree.workspaces.first?.orchestrator
        #expect(idle?.status == .idle(since: StoreFixture.date(2)))
        #expect(idle?.outputTokens == 0)
        #expect(idle?.status.needsYou == false)

        await store.apply(.status(sessionID: "session-a", activity: .working, occurredAt: StoreFixture.date(3)))
        let resumed = await store.tree.workspaces.first?.orchestrator
        #expect(resumed?.status == .working)
        #expect(resumed?.outputTokens == 0)
    }

    @Test func workingStatusWhileWaitingKeepsTheWaitUntilCleared() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let store = StoreFixture.pipelines(clock: clock).store
        await store.apply(.sessionAppeared(StoreFixture.session(at: 0)))
        await store.apply(.status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(1)))
        await store.apply(.status(sessionID: "session-a", activity: .waitingForYou, occurredAt: StoreFixture.date(2)))
        await store.apply(.status(sessionID: "session-a", activity: .working, occurredAt: StoreFixture.date(3)))
        let agent = await store.tree.workspaces.first?.orchestrator
        #expect(agent?.status == .working)
        #expect(agent?.outputTokens == 0)
        #expect(agent?.lastTokenAt == StoreFixture.date(0))
    }
}
