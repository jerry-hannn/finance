import SwiftUI
import Charts
import DuetCore

/// Copilot Money-inspired cumulative daily spending pace chart showing actual spend,
/// ideal linear budget line, and previous month's ghost trajectory.
struct SpendingPaceChartView: View {
    let points: [SpendingPacePoint]
    let status: BudgetPaceStatus
    let currencyCode: String

    private var accentColor: Color {
        switch status {
        case .onTrack: return DuetTheme.mint
        case .watchPace: return DuetTheme.amber
        case .overBudget: return DuetTheme.coral
        }
    }

    var body: some View {
        Chart {
            // Previous month ghost trajectory
            ForEach(points) { point in
                LineMark(
                    x: .value("Day", point.day),
                    y: .value("Last Month", NSDecimalNumber(decimal: point.previousMonthCumulative).doubleValue),
                    series: .value("Series", "Last Month")
                )
                .foregroundStyle(Color.white.opacity(0.16))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
            }

            // Ideal linear budget pace line
            ForEach(points) { point in
                LineMark(
                    x: .value("Day", point.day),
                    y: .value("Ideal", NSDecimalNumber(decimal: point.idealCumulative).doubleValue),
                    series: .value("Series", "Ideal")
                )
                .foregroundStyle(DuetTheme.cyan.opacity(0.65))
                .lineStyle(StrokeStyle(lineWidth: 1.8, dash: [6, 4]))
            }

            // Actual cumulative spend area + glowing line
            ForEach(points) { point in
                if let actual = point.actualCumulative {
                    let yVal = NSDecimalNumber(decimal: actual).doubleValue
                    AreaMark(
                        x: .value("Day", point.day),
                        y: .value("Actual", yVal)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [accentColor.opacity(0.32), accentColor.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("Day", point.day),
                        y: .value("Actual", yVal),
                        series: .value("Series", "Actual")
                    )
                    .foregroundStyle(accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
            }

            // Glowing terminal dot on today's cumulative spend
            if let latest = points.last(where: { $0.actualCumulative != nil }),
               let actual = latest.actualCumulative {
                PointMark(
                    x: .value("Day", latest.day),
                    y: .value("Actual", NSDecimalNumber(decimal: actual).doubleValue)
                )
                .symbolSize(80)
                .foregroundStyle(accentColor)
            }
        }
        .chartXAxis {
            AxisMarks(values: [1, 8, 15, 22, 30]) { value in
                AxisValueLabel {
                    if let day = value.as(Int.self) {
                        Text("\(day)")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.white.opacity(0.06))
                AxisValueLabel {
                    if let num = value.as(Double.self) {
                        Text(CurrencyFormatter.format(Decimal(num), currencyCode: currencyCode, compact: true))
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }
            }
        }
        .frame(height: 165)
    }
}
