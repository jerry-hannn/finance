import SwiftUI
import Charts
import DuetCore

/// Clean Copilot-inspired cumulative spending pace chart comparing actual spend,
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
            ForEach(points) { point in
                LineMark(
                    x: .value("Day", point.day),
                    y: .value("Last Month", NSDecimalNumber(decimal: point.previousMonthCumulative).doubleValue),
                    series: .value("Series", "Last Month")
                )
                .foregroundStyle(Color.white.opacity(0.14))
                .lineStyle(StrokeStyle(lineWidth: 1.25, dash: [3, 4]))
            }

            ForEach(points) { point in
                LineMark(
                    x: .value("Day", point.day),
                    y: .value("Ideal", NSDecimalNumber(decimal: point.idealCumulative).doubleValue),
                    series: .value("Series", "Ideal")
                )
                .foregroundStyle(Color.white.opacity(0.32))
                .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [5, 4]))
            }

            ForEach(points) { point in
                if let actual = point.actualCumulative {
                    let yVal = NSDecimalNumber(decimal: actual).doubleValue
                    AreaMark(
                        x: .value("Day", point.day),
                        y: .value("Actual", yVal)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [accentColor.opacity(0.18), accentColor.opacity(0.0)],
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
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }

            if let latest = points.last(where: { $0.actualCumulative != nil }),
               let actual = latest.actualCumulative {
                PointMark(
                    x: .value("Day", latest.day),
                    y: .value("Actual", NSDecimalNumber(decimal: actual).doubleValue)
                )
                .symbolSize(55)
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
        .frame(height: 158)
    }
}
