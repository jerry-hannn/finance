import SwiftUI
import Charts
import DuetCore

/// Monarch-style Cashflow dashboard with Income, Spending, Net Savings, Savings Rate %,
/// 6-month trend bars, and top category breakdown.
struct CashflowSectionView: View {
    @Environment(DuetAppModel.self) private var model

    var body: some View {
        let cf = model.cashflowSummary
        let history = model.cashflowHistory
        let breakdown = model.categoryBreakdown

        VStack(spacing: 16) {
            // Hero Net Savings & Savings Rate Card
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("NET CASHFLOW")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)
                        Text(model.formatWhole(cf.netSavings, showSign: true))
                            .font(.system(size: 32, weight: .black, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(cf.netSavings >= 0 ? DuetTheme.mint : DuetTheme.coral)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(CurrencyFormatter.formatPercent(cf.savingsRatePercent, decimals: 1))
                            .font(.title3.weight(.black))
                            .monospacedDigit()
                            .foregroundStyle(cf.savingsRatePercent >= 20 ? DuetTheme.mint : DuetTheme.amber)
                        Text("Savings Rate")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }

                HStack(spacing: 12) {
                    cashflowPill(label: "Income", value: model.formatWhole(cf.income), color: DuetTheme.mint)
                    cashflowPill(label: "Spending", value: model.formatWhole(cf.spending), color: DuetTheme.coral)
                }
            }
            .duetCard(glow: cf.netSavings >= 0 ? DuetTheme.mint : DuetTheme.coral)

            // 6-Month Cashflow Bar Chart
            VStack(alignment: .leading, spacing: 12) {
                Text("6-MONTH CASHFLOW TREND")
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(DuetTheme.textMuted)

                Chart {
                    ForEach(history) { item in
                        BarMark(
                            x: .value("Month", item.month.shortTitle),
                            y: .value("Amount", NSDecimalNumber(decimal: item.income).doubleValue)
                        )
                        .foregroundStyle(DuetTheme.mint.opacity(0.85))
                        .position(by: .value("Kind", "Income"))
                        .cornerRadius(4)

                        BarMark(
                            x: .value("Month", item.month.shortTitle),
                            y: .value("Amount", NSDecimalNumber(decimal: item.spending).doubleValue)
                        )
                        .foregroundStyle(DuetTheme.coral.opacity(0.85))
                        .position(by: .value("Kind", "Spending"))
                        .cornerRadius(4)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { val in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel {
                            if let d = val.as(Double.self) {
                                Text(CurrencyFormatter.format(Decimal(d), currencyCode: model.profile.currencyCode, compact: true))
                                    .font(.caption2)
                                    .foregroundStyle(DuetTheme.textMuted)
                            }
                        }
                    }
                }
                .frame(height: 175)
            }
            .duetCard()

            // Top Spending Categories
            VStack(alignment: .leading, spacing: 12) {
                Text("WHERE YOUR MONEY WENT")
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(DuetTheme.textMuted)

                if breakdown.isEmpty {
                    Text("No expenses logged for this month yet.")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                } else {
                    ForEach(breakdown) { slice in
                        VStack(spacing: 6) {
                            HStack(spacing: 10) {
                                CategoryBadge(category: slice.category, size: 32)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(slice.category.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(DuetTheme.textPrimary)
                                    Text("\(slice.transactionCount) transaction\(slice.transactionCount == 1 ? "" : "s")")
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textMuted)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(model.formatCurrency(slice.amount))
                                        .font(.subheadline.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(DuetTheme.textPrimary)
                                    Text(CurrencyFormatter.formatPercent(slice.shareOfTotal * 100, decimals: 0))
                                        .font(.caption2)
                                        .foregroundStyle(Color(hex: slice.category.colorHex))
                                }
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.06))
                                    Capsule()
                                        .fill(Color(hex: slice.category.colorHex))
                                        .frame(width: max(6, geo.size.width * slice.shareOfTotal))
                                }
                            }
                            .frame(height: 5)
                        }
                    }
                }
            }
            .duetCard()
        }
    }

    private func cashflowPill(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(DuetTheme.surfaceElevated))
    }
}
