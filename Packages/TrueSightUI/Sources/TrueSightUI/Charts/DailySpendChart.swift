import Charts
import SwiftUI
import TrueSightCore

/// How many days the spend chart covers: 14 in the popover, 7 in the Large widget.
public enum DailySpendRange: Sendable, Equatable {
    case sevenDays
    case fourteenDays

    public var dayCount: Int {
        switch self {
        case .sevenDays: 7
        case .fourteenDays: 14
        }
    }

    public var title: String {
        "Daily spend · \(dayCount) days"
    }
}

/// The daily spend chart: thin rounded stacked bars, today at full opacity and earlier days at 70 percent.
public struct DailySpendChart: View {
    private let days: [DailySpendPoint]
    private let range: DailySpendRange
    private let isWidget: Bool
    /// How today's amount was obtained. The chart never prints a number without it.
    private let source: CostSource
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.trueSightAppearance) private var appearance

    private var contrastLevel: ColorSchemeContrast {
        TrueSightAccessibility.contrast(appearance, system: systemContrast)
    }

    public init(
        days: [DailySpendPoint],
        range: DailySpendRange = .fourteenDays,
        isWidget: Bool = false,
        source: CostSource = .estimated
    ) {
        self.days = days
        self.range = range
        self.isWidget = isWidget
        self.source = source
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: TrueSightSpacing.space1) {
            TrueSightSectionLabel(range.title, isWidget: isWidget)
            Text(todayHeadline)
                .font(isWidget ? TrueSightUIFont.chartHeadlineCompact : TrueSightUIFont.chartHeadline)
                .foregroundStyle(TrueSightInk.primary(for: colorScheme))
                .monospacedDigit()
            chart
        }
    }

    private var visibleDays: [DailySpendPoint] {
        ChartAccessibility.visibleDays(days, range: range)
    }

    private var todayHeadline: String {
        Self.headline(todayUSD: visibleDays.last?.totalUSD ?? 0, source: source)
    }

    /// The headline always carries the label its number earned.
    public static func headline(todayUSD: Double, source: CostSource) -> String {
        "\(SpendFigure(amountUSD: todayUSD, source: source).displayText) today"
    }

    private var chart: some View {
        Chart {
            ForEach(visibleDays) { day in
                ForEach(Provider.allCases, id: \.self) { provider in
                    let amount = day.spend(for: provider)
                    if amount > 0 {
                        BarMark(
                            x: .value("Day", day.date, unit: .day),
                            y: .value("Spend", amount),
                            width: .fixed(TrueSightUIStyle.chartBarWidth)
                        )
                        .foregroundStyle(by: .value("Provider", provider.name))
                        .cornerRadius(TrueSightUIStyle.chartCornerRadius)
                        .opacity(isToday(day) ? TrueSightUIStyle.chartTodayOpacity : TrueSightUIStyle.chartPastOpacity)
                    }
                }
            }
        }
        .chartForegroundStyleScale(
            domain: Provider.allCases.map(\.name),
            range: Provider.allCases.map { $0.color(for: colorScheme) }
        )
        .chartLegend(.hidden)
        .chartYScale(domain: 0...max(1, (visibleDays.map(\.totalUSD).max() ?? 0) * 1.15))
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
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(isWidget ? TrueSightUIFont.chartAxisWidget : TrueSightUIFont.chartAxis)
                    .foregroundStyle(TrueSightInk.tertiary(for: colorScheme, contrast: contrastLevel))
            }
        }
        .frame(height: TrueSightUIStyle.spendChartHeight)
        .accessibilityLabel(ChartAccessibility.spendTitle(range: range))
        .accessibilityChartDescriptor(
            DailySpendChartDescriptor(days: visibleDays, range: range, source: source)
        )
    }

    private func isToday(_ day: DailySpendPoint) -> Bool {
        day.id == visibleDays.last?.id
    }
}
