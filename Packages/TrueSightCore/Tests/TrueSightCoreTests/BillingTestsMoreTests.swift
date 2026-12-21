import Foundation
import Testing
import TrueSightCore

extension BillingTests {
    @Test func aFixedWindowResetsOnItsGridAndClearsTheBurn() {
        let window = QuotaWindow(preset: .claudePro, style: .reset, interval: 5 * 3600, limitUSD: 20)
        var state = QuotaWindowState(window: window, startedAt: Self.referenceDate)
        state.book(4.00)

        #expect(abs(state.usedUSD - 4.00) < 0.000_001)
        #expect(abs(state.headroomUSD - 16.00) < 0.000_001)
        #expect(state.percentUsed == 20)
        #expect(state.isExpired(at: Self.referenceDate.addingTimeInterval(3600)) == false)

        state.advance(to: Self.referenceDate.addingTimeInterval(5 * 3600 + 60))

        #expect(state.usedUSD == 0)
        #expect(abs(state.headroomUSD - 20) < 0.000_001)
        #expect(state.startedAt == Self.referenceDate.addingTimeInterval(5 * 3600))
        #expect(state.resetsAt == Self.referenceDate.addingTimeInterval(10 * 3600))
    }

    @Test func aRollingWindowReanchorsWhenItExpiresAndKeepsItsBurnInsideTheWindow() {
        let window = QuotaWindow(preset: .custom, style: .rolling, interval: 3600, limitUSD: 10)
        var state = QuotaWindowState(window: window, startedAt: Self.referenceDate)
        state.book(3.50)
        let bookTime = Self.referenceDate.addingTimeInterval(1800)

        state.advance(to: bookTime)
        #expect(abs(state.usedUSD - 3.50) < 0.000_001)
        #expect(abs(state.headroomUSD - 6.50) < 0.000_001)
        #expect(state.percentUsed == 35)

        let afterReset = Self.referenceDate.addingTimeInterval(3601)
        state.advance(to: afterReset)

        #expect(state.usedUSD == 0)
        #expect(state.startedAt == afterReset)
        #expect(state.resetsAt == afterReset.addingTimeInterval(3600))
        #expect(state.isOverWindow == false)
    }

    @Test func burnPastTheCeilingReadsAsFullHeadroomRatherThanNegative() {
        let window = QuotaWindow(preset: .custom, interval: 3600, limitUSD: 10)
        var state = QuotaWindowState(window: window, startedAt: Self.referenceDate)
        state.book(14.00)

        #expect(state.headroomUSD == 0)
        #expect(state.percentUsed == 100)
        #expect(state.isOverWindow)
    }

}
