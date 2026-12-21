import SwiftUI
import TrueSightCore

/// Remembers whether the first-open readout count-up has played in this launch.
@MainActor
enum LaunchReadoutMotion {
    static var hasCountedUp = false
}

/// The header spend readout while it counts from zero to its value. The animation interpolates
/// `progress`, so every frame is a real formatted dollar amount with tabular digits.
struct CountUpUSD: View, Animatable {
    var progress: Double
    let amountUSD: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Text(TrueSightFormatting.cost(amountUSD * clampedProgress))
            .monospacedDigit()
    }

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }
}
