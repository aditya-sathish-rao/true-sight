import SurgeCore
import SurgeUI
import SwiftUI

/// First-run empty state showing detected local harnesses, proxy hint, and a shortcut to Settings.
struct EmptyAgentsCard: View {
    let settings: SurgeSettings
    @State private var sources: [DetectedSource] = []
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.openSettings) private var openSettings

    private var detectedColor: Color {
        colorScheme == .dark ? SurgeColors.green(for: colorScheme) : SurgeColors.emerald(for: colorScheme)
    }

    private var detectedTextColor: Color {
        colorScheme == .dark ? SurgeColors.green(for: colorScheme) : SurgeInk.primary(for: colorScheme)
    }

    var body: some View {
        SurgeCard {
            VStack(alignment: .leading, spacing: SurgeSpacing.space2) {
                Text("No active agents")
                    .font(SurgeTypography.title)
                    .foregroundStyle(SurgeInk.primary(for: colorScheme))
                VStack(alignment: .leading, spacing: SurgeSpacing.space1) {
                    ForEach(sources) { source in
                        HStack(spacing: SurgeSpacing.space2) {
                            Circle()
                                .fill(
                                    source.isDetected
                                        ? detectedColor
                                        : SurgeInk.tertiary(for: colorScheme, contrast: systemContrast).opacity(0.5)
                                )
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                            Text(source.displayName)
                                .font(SurgeTypography.meta)
                                .foregroundStyle(SurgeInk.primary(for: colorScheme))
                            Spacer(minLength: SurgeSpacing.space2)
                            Text(source.isDetected ? "Detected" : "Not found")
                                .font(SurgeTypography.meta)
                                .foregroundStyle(
                                    source.isDetected
                                        ? detectedTextColor
                                        : SurgeInk.secondary(for: colorScheme, contrast: systemContrast)
                                )
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("Proxy workers: 127.0.0.1:8899/deepseek or /openrouter")
                    .font(SurgeTypography.meta)
                    .foregroundStyle(SurgeInk.secondary(for: colorScheme, contrast: systemContrast))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("Open Settings…") {
                    openSettings()
                }
                .buttonStyle(.plain)
                .font(SurgeTypography.meta)
                .foregroundStyle(SurgeInk.primary(for: colorScheme))
                .padding(.vertical, SurgeSpacing.space1)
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
