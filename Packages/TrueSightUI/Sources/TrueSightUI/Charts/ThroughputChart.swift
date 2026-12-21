import Charts
import SwiftUI
import TrueSightCore

/// Throughput over the last 30 minutes: white line, soft fill, endpoint dot, zero baseline and a
/// trailing y-axis. Every chart carries its headline and summary above it.
public struct ThroughputChart: View {
    private let samples: [ThroughputSample]
    private let summary: ThroughputSummary
    private let tokenSummary: TokenSummary?
    private let isWidget: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast {
        TrueSightAccessibility.contrast(appearance, system: systemContrast)
    }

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
        VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
            if let tokenSummary {
                overallTokensHeader(tokenSummary)
                TrueSightSectionLabel("Throughput · 30 min", isWidget: isWidget)
                    .padding(.top, TrueSightSpacing.space2)
                HStack(alignment: .firstTextBaseline, spacing: TrueSightSpacing.space2) {
                    Text(summary.headline)
                        .font(TrueSightUIFont.balanceAmount)
                        .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                        .monospacedDigit()
                    Text(summary.caption)
                        .font(TrueSightUIFont.chartCaption)
                        .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
                        .lineLimit(1)
                }
            } else {
                TrueSightSectionLabel("Throughput · 30 min", isWidget: isWidget)
                Text(summary.headline)
                    .font(isWidget ? TrueSightUIFont.chartHeadlineCompact : TrueSightUIFont.chartHeadline)
                    .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                    .monospacedDigit()
                Text(summary.caption)
                    .font(TrueSightUIFont.chartCaption)
                    .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
            }
            chart
        }
    }

    private func overallTokensHeader(_ tokenSummary: TokenSummary) -> some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.space2) {
            TrueSightSectionLabel("Overall tokens", isWidget: isWidget)
            HStack(spacing: TrueSightSpacing.space2) {
                tokenMetric(label: "Today", value: tokenSummary.today)
                tokenMetric(label: "7 days", value: tokenSummary.week)
                tokenMetric(label: "30 days", value: tokenSummary.month)
            }
        }
    }

    private func tokenMetric(label: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(TokenCountFormat.text(value))
                .font(TrueSightUIFont.chartHeadlineCompact)
                .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label)
                .font(TrueSightUIFont.chartCaption)
                .foregroundStyle(TrueSightInk.secondary(for: colorScheme, contrast: contrastLevel))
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
                            TrueSightInk.primary(for: colorScheme).opacity(0.20),
                            TrueSightInk.primary(for: colorScheme).opacity(0),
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
                .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .interpolationMethod(.catmullRom)
            }
            if let last = samples.last {
                PointMark(
                    x: .value("Time", last.date),
                    y: .value("Tokens per second", last.tokensPerSecond)
                )
                .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                .symbolSize(TrueSightUIStyle.chartPointSize)
            }
        }
        .chartYScale(domain: 0...max(1, (samples.map(\.tokensPerSecond).max() ?? 0) * 1.15))
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) {
                AxisGridLine().foregroundStyle(
                    TrueSightInk.primary(for: colorScheme).opacity(TrueSightUIStyle.chartGridOpacity)
                )
                AxisValueLabel()
                    .font(isWidget ? TrueSightUIFont.chartAxisWidget : TrueSightUIFont.chartAxis)
                    .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) {
                AxisTick().foregroundStyle(
                    TrueSightInk.primary(for: colorScheme).opacity(TrueSightUIStyle.chartTickOpacity)
                )
                AxisValueLabel(format: .dateTime.hour().minute())
                    .font(isWidget ? TrueSightUIFont.chartAxisWidget : TrueSightUIFont.chartAxis)
                    .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
            }
        }
        .frame(height: TrueSightUIStyle.throughputChartHeight)
        .accessibilityLabel("Throughput over the last 30 minutes")
        .accessibilityChartDescriptor(ThroughputChartDescriptor(samples: samples))
    }
}
