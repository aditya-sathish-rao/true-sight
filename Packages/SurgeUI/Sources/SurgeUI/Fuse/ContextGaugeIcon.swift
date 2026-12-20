import SurgeCore
import SwiftUI

/// Compact circular context gauge icon whose arc shifts color with `ContextLevel`.
public struct ContextGaugeIcon: View {
    private let ratio: Double
    private let level: ContextLevel
    private let size: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.surgeAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast {
        SurgeAccessibility.contrast(appearance, system: systemContrast)
    }

    public init(ratio: Double, level: ContextLevel, size: CGFloat = 12) {
        self.ratio = ratio
        self.level = level
        self.size = size
    }

    public var body: some View {
        let clamped = min(max(ratio, 0), 1)
        let strokeWidth = max(1.6, size * 0.18)

        ZStack {
            Circle()
                .stroke(SurgeUIStyle.fuseTrack(for: colorScheme), lineWidth: strokeWidth)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    arcColor(clampedRatio: clamped),
                    style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .padding(strokeWidth / 2)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func arcColor(clampedRatio: Double) -> Color {
        switch level {
        case .normal:
            if clampedRatio <= 0 {
                return SurgeInk.secondary(for: colorScheme, contrast: contrastLevel)
            }
            return colorScheme == .light ? SurgeColors.emerald(for: colorScheme) : SurgeColors.green(for: colorScheme)
        case .high:
            return SurgeColors.caution(for: colorScheme)
        case .nearLimit:
            return SurgeColors.alert(for: colorScheme)
        }
    }
}
