import SwiftUI
import TrueSightCore
import TrueSightUI

/// First-run empty state showing detected local harnesses, proxy hint, and a shortcut to Settings.
struct EmptyAgentsCard: View {
    let settings: TrueSightSettings
    @State private var sources: [DetectedSource] = []
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.openSettings) private var openSettings

    private var detectedColor: Color {
        colorScheme == .dark ? TrueSightColors.green(for: colorScheme) : TrueSightColors.emerald(for: colorScheme)
    }

    private var detectedTextColor: Color {
        colorScheme == .dark ? TrueSightColors.green(for: colorScheme) : TrueSightInk.primary(for: colorScheme)
    }

    var body: some View {
        TrueSightCard {
            VStack(alignment: .leading, spacing: TrueSightSpacing.space2) {
                TrueSightEmptyState()
                VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
                    ForEach(sources) { source in
                        HStack(spacing: TrueSightSpacing.space2) {
                            Circle()
                                .fill(
                                    source.isDetected
                                        ? detectedColor
                                        : TrueSightInk.tertiary(for: colorScheme, contrast: systemContrast).opacity(0.5)
                                )
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                            Text(source.displayName)
                                .font(TrueSightTypography.meta)
                                .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                            Spacer(minLength: TrueSightSpacing.space2)
                            Text(source.isDetected ? "Detected" : "Not found")
                                .font(TrueSightTypography.meta)
                                .foregroundStyle(
                                    source.isDetected
                                        ? detectedTextColor
                                        : TrueSightInk.secondary(for: colorScheme, contrast: systemContrast)
                                )
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Button("Open Settings…") {
                    openSettings()
                }
                .buttonStyle(.plain)
                .font(TrueSightTypography.meta)
                .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                .padding(.vertical, TrueSightSpacing.space1)
                .contentShape(Rectangle())
            }
        }
        .task {
            sources = settings.detectedSources()
        }
        .onChange(of: settings.disabledSourceIDs) {
            sources = settings.detectedSources()
        }
    }
}
