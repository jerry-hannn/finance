import SwiftUI
import Charts
import DuetCore

/// Cashflow dashboard with Income, Spending, Net Savings, Savings Rate %,
/// 6-month trend bars, and top category breakdown.
struct CashflowSectionView: View {
    @Environment(DuetAppModel.self) private var model

    var body: some View {
        let cf = model.cashflowSummary
        let history = model.cashflowHistory
        let breakdown = model.categoryBreakdown

        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        SectionLabel("Net Cashflow")
                        Text(model.formatWhole(cf.netSavings, showSign: true))
                            .font(.system(size: 30, weight: .semibold))
                            .tracking(-0.6)
                            .monospacedDigit()
                            .foregroundStyle(cf.netSavings >= 0 ? DuetTheme.mint : DuetTheme.coral)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(CurrencyFormatter.formatPercent(cf.savingsRatePercent, decimals: 1))
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("Savings rate")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }

                HStack(spacing: 10) {
                    cashflowPill(label: "Income", value: model.formatWhole(cf.income), color: DuetTheme.mint)
                    cashflowPill(label: "Spending", value: model.formatWhole(cf.spending), color: DuetTheme.coral)
                    if cf.invested > 0 {
                        cashflowPill(label: "Invested", value: model.formatWhole(cf.invested), color: DuetTheme.cyan)
                    }
                }
            }
            .duetCard()

            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("6-Month Trend")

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
                        .foregroundStyle(Color.white.opacity(0.28))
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
                .frame(height: 170)
            }
            .duetCard()

            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Spending Breakdown")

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
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(DuetTheme.textPrimary)
                                    Text("\(slice.transactionCount) transaction\(slice.transactionCount == 1 ? "" : "s")")
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textMuted)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(model.formatCurrency(slice.amount))
                                        .font(.subheadline.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(DuetTheme.textPrimary)
                                    Text(CurrencyFormatter.formatPercent(slice.shareOfTotal * 100, decimals: 0))
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textSecondary)
                                }
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.06))
                                    Capsule()
                                        .fill(Color(hex: slice.category.colorHex))
                                        .frame(width: max(4, geo.size.width * slice.shareOfTotal))
                                }
                            }
                            .frame(height: 4)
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
                .font(.headline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DuetTheme.surfaceElevated))
    }
}
