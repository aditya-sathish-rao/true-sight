import Charts
import SurgeCore
import SwiftUI

/// Throughput over the last 30 minutes: white line, soft fill, endpoint dot, zero baseline and a
/// trailing y-axis. Every chart carries its headline and summary above it.
public struct ThroughputChart: View {
    private let samples: [ThroughputSample]
    private let summary: ThroughputSummary
    private let tokenSummary: TokenSummary?
    private let isWidget: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.surgeAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast { SurgeAccessibility.contrast(appearance, system: systemContrast) }

    public init(
        samples: [ThroughputSample],
        tokenSummary: TokenSummary? = nil,
        isWidget: Bool = false
    ) {
        self.samples = samples
        summary = ThroughputSummary(samples: samples)
        self.tokenSummary = tokenSummary
        self.isWidget = isWidget
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SurgeSpacing.space1) {
            if let tokenSummary {
                overallTokensHeader(tokenSummary)
                SurgeSectionLabel("Throughput · 30 min", isWidget: isWidget)
                    .padding(.top, SurgeSpacing.space2)
                HStack(alignment: .firstTextBaseline, spacing: SurgeSpacing.space2) {
                    Text(summary.headline)
                        .font(SurgeUIFont.balanceAmount)
                        .foregroundStyle(SurgeInk.primary(for: colorScheme))
                        .monospacedDigit()
                    Text(summary.caption)
                        .font(SurgeUIFont.chartCaption)
                        .foregroundStyle(SurgeInk.secondary(for: colorScheme, contrast: contrastLevel))
                        .lineLimit(1)
                }
            } else {
                SurgeSectionLabel("Throughput · 30 min", isWidget: isWidget)
                Text(summary.headline)
                    .font(isWidget ? SurgeUIFont.chartHeadlineCompact : SurgeUIFont.chartHeadline)
                    .foregroundStyle(SurgeInk.primary(for: colorScheme))
                    .monospacedDigit()
                Text(summary.caption)
                    .font(SurgeUIFont.chartCaption)
                    .foregroundStyle(SurgeInk.secondary(for: colorScheme, contrast: contrastLevel))
            }
            chart
        }
    }

    private func overallTokensHeader(_ tokenSummary: TokenSummary) -> some View {
        VStack(alignment: .leading, spacing: SurgeSpacing.space2) {
            SurgeSectionLabel("Overall tokens", isWidget: isWidget)
            HStack(spacing: SurgeSpacing.space2) {
                tokenMetric(label: "Today", value: tokenSummary.today)
                tokenMetric(label: "7 days", value: tokenSummary.week)
                tokenMetric(label: "30 days", value: tokenSummary.month)
            }
        }
    }

    private func tokenMetric(label: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(TokenCountFormat.text(value))
                .font(SurgeUIFont.chartHeadlineCompact)
                .foregroundStyle(SurgeInk.primary(for: colorScheme))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label)
                .font(SurgeUIFont.chartCaption)
                .foregroundStyle(SurgeInk.secondary(for: colorScheme, contrast: contrastLevel))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(TokenCountFormat.text(value)) tokens")
    }

    private var chart: some View {
        Chart {
            ForEach(samples) { sample in
                AreaMark(
                    x: .value("Time", sample.date),
                    y: .value("Tokens per second", sample.tokensPerSecond)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            SurgeInk.primary(for: colorScheme).opacity(0.20),
                            SurgeInk.primary(for: colorScheme).opacity(0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)
                LineMark(
                    x: .value("Time", sample.date),
                    y: .value("Tokens per second", sample.tokensPerSecond)
                )
                .foregroundStyle(SurgeInk.primary(for: colorScheme))
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .interpolationMethod(.catmullRom)
            }
            if let last = samples.last {
                PointMark(
                    x: .value("Time", last.date),
                    y: .value("Tokens per second", last.tokensPerSecond)
                )
                .foregroundStyle(SurgeInk.primary(for: colorScheme))
                .symbolSize(SurgeUIStyle.chartPointSize)
            }
        }
        .chartYScale(domain: 0...max(1, (samples.map(\.tokensPerSecond).max() ?? 0) * 1.15))
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) {
                AxisGridLine().foregroundStyle(
                    SurgeInk.primary(for: colorScheme).opacity(SurgeUIStyle.chartGridOpacity)
                )
                AxisValueLabel()
                    .font(isWidget ? SurgeUIFont.chartAxisWidget : SurgeUIFont.chartAxis)
                    .foregroundStyle(SurgeInk.tertiary(for: colorScheme, contrast: contrastLevel))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) {
                AxisTick().foregroundStyle(
                    SurgeInk.primary(for: colorScheme).opacity(SurgeUIStyle.chartTickOpacity)
                )
                AxisValueLabel(format: .dateTime.hour().minute())
                    .font(isWidget ? SurgeUIFont.chartAxisWidget : SurgeUIFont.chartAxis)
                    .foregroundStyle(SurgeInk.tertiary(for: colorScheme, contrast: contrastLevel))
            }
        }
        .frame(height: SurgeUIStyle.throughputChartHeight)
        .accessibilityLabel("Throughput over the last 30 minutes")
        .accessibilityChartDescriptor(ThroughputChartDescriptor(samples: samples))
    }
}
