import SwiftUI
import TrueSightCore
import TrueSightIngestTailer
import TrueSightUI

/// The Sources section of Settings: which local harness transcript directories True Sight tails.
struct SourcesSettingsSection: View {
    @Bindable var settings: TrueSightSettings
    @State private var sources: [DetectedSource] = []
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Section("Sources") {
            ForEach(sources) { source in
                sourceRow(for: source)
            }
            caption(
                "Toggling a source takes effect when True Sight next starts. Local proxy workers "
                    + "work automatically on http://127.0.0.1:8899/deepseek and /openrouter."
            )
        }
        .task {
            refreshSources()
        }
        .onChange(of: settings.disabledSourceIDs) {
            refreshSources()
        }
    }

    private func sourceRow(for source: DetectedSource) -> some View {
        Toggle(isOn: sourceBinding(for: source.kind)) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: TrueSightSpacing.space2) {
                    Text(source.displayName)
                        .font(TrueSightTypography.body)
                    statusIndicator(isDetected: source.isDetected)
                }
                Text(source.rootPath)
                    .font(TrueSightTypography.path)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private func statusIndicator(isDetected: Bool) -> some View {
        HStack(spacing: TrueSightSpacing.space1) {
            Circle()
                .fill(isDetected ? detectedColor : Color.secondary.opacity(0.45))
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(isDetected ? "Detected" : "Not found")
                .font(TrueSightTypography.meta)
                .foregroundStyle(isDetected ? detectedTextColor : .secondary)
        }
    }

    private var detectedColor: Color {
        colorScheme == .dark ? TrueSightColors.green(for: colorScheme) : TrueSightColors.emerald(for: colorScheme)
    }

    private var detectedTextColor: Color {
        colorScheme == .dark ? TrueSightColors.green(for: colorScheme) : .primary
    }

    private func sourceBinding(for kind: TranscriptSourceKind) -> Binding<Bool> {
        Binding(
            get: { settings.isSourceEnabled(kind) },
            set: { settings.setSourceEnabled($0, for: kind) }
        )
    }

    private func refreshSources() {
        sources = settings.detectedSources()
    }

    /// Settings is a system form, so its captions take the system secondary colour.
    private func caption(_ text: String) -> some View {
        Text(text)
            .font(TrueSightTypography.meta)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
