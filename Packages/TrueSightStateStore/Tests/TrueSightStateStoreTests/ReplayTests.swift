import Foundation
import Testing
import TrueSightCore

@testable import TrueSightStateStore

struct ReplayTests {
    @Test func replayStateStaysSetThroughAppearanceAndTurnsUntilTheFinalReplayTurn() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let harness = StoreFixture.pipelines(clock: clock)

        await harness.store.apply(.sessionAppeared(StoreFixture.session(isReplay: true, at: 0)))
        var tree = await harness.store.tree
        #expect(tree.workspaces.first?.orchestrator.isReplaying == true)

        await harness.store.apply(
            .turnAppended(StoreFixture.turn(input: 10, at: 10, eventID: "turn-1"))
        )
        tree = await harness.store.tree
        #expect(tree.workspaces.first?.orchestrator.isReplaying == true)
        #expect(tree.workspaces.first?.orchestrator.inputTokens == 10)

        await harness.store.apply(
            .turnAppended(StoreFixture.turn(input: 20, at: 20, eventID: "turn-2", endsReplay: true))
        )
        tree = await harness.store.tree
        #expect(tree.workspaces.first?.orchestrator.isReplaying == false)
        #expect(tree.workspaces.first?.orchestrator.inputTokens == 30)

        await harness.store.apply(
            .turnAppended(StoreFixture.turn(input: 5, at: 30, eventID: "turn-3"))
        )
        tree = await harness.store.tree
        #expect(tree.workspaces.first?.orchestrator.isReplaying == false)
        #expect(tree.workspaces.first?.orchestrator.inputTokens == 35)
    }

    @Test func normalTurnEndingDoesNotRaiseAttention() async {
        let clock = TestClock(StoreFixture.referenceDate)
        let harness = StoreFixture.pipelines(clock: clock)
        await harness.store.apply(.sessionAppeared(StoreFixture.session(at: 0)))

        await harness.store.apply(
            .turnAppended(StoreFixture.turn(output: 50, at: 10, awaitsUser: true))
        )

        let tree = await harness.store.tree
        #expect(tree.attentionCount == 0)
        #expect(tree.workspaces.first?.needsYou == false)
        #expect(tree.workspaces.first?.orchestrator.status == .idle(since: StoreFixture.date(10)))
    }
}
