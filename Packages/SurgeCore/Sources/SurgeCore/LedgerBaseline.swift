import Foundation

struct LedgerBaselinePlan: Equatable {
    let supersedesPartialBaseline: Bool
    let resetsCounters: Bool
    let baselineIsPartial: Bool
    private let resetToCurrent: Bool

    init(
        previousIsPartialBaseline: Bool?,
        countsFromStart: Bool,
        wasActive: Bool,
        returnedAfterAbsence: Bool,
        decreased: Bool
    ) {
        let supersedes =
            previousIsPartialBaseline == true
            && countsFromStart
            && !wasActive
            && !returnedAfterAbsence
        let resets = !supersedes && (countsFromStart == false || returnedAfterAbsence)
        supersedesPartialBaseline = supersedes
        resetsCounters = resets
        resetToCurrent = resets && (!wasActive || decreased)
        if supersedes {
            baselineIsPartial = false
        } else if resets {
            baselineIsPartial = countsFromStart == false || returnedAfterAbsence
        } else {
            baselineIsPartial = previousIsPartialBaseline ?? false
        }
    }

    func increase<T: Comparable & AdditiveArithmetic>(previous: T?, current: T) -> T {
        if supersedesPartialBaseline { return .zero }
        guard let previous else { return current }
        if resetToCurrent { return current }
        return max(current - previous, .zero)
    }

    func baseline<T: Comparable & AdditiveArithmetic>(previous: T?, current: T) -> T {
        if supersedesPartialBaseline || resetsCounters { return current }
        guard let previous else { return current }
        return max(previous, current)
    }
}
