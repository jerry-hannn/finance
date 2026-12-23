import SwiftUI
import Charts
import DuetCore

/// Detailed view for a manual or synced account with balance history chart, instant balance editor, and account transactions.
struct AccountDetailView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let accountId: UUID
    @State private var showEditBalance = false
    @State private var balanceText = ""

    private var account: Account? {
        model.account(for: accountId)
    }

    private var accountTransactions: [DuetCore.Transaction] {
        model.data.transactions.filter { $0.accountId == accountId }
    }

    var body: some View {
        ScrollView {
            if let acct = account {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        Text(acct.type.emoji)
                            .font(.system(size: 44))
                        Text(acct.name)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("\(acct.institution) • \(acct.ownership.displayName(for: model.profile)) • \(acct.isManual ? "Manual" : "Synced")")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)

                        Text(model.formatCurrency(acct.balance))
                            .font(.system(size: 38, weight: .black, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(acct.type.isLiability ? DuetTheme.coral : DuetTheme.mint)

                        Button {
                            balanceText = "\(acct.balance)"
                            showEditBalance = true
                        } label: {
                            Label("Update Balance", systemImage: "pencil.circle.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(DuetTheme.canvas)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(DuetTheme.mint))
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .duetCard(glow: acct.type.isLiability ? DuetTheme.coral : DuetTheme.mint)

                    // Balance history chart
                    if acct.balanceHistory.count >= 2 {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("BALANCE HISTORY")
                                .font(.caption2.weight(.bold))
                                .tracking(1.1)
                                .foregroundStyle(DuetTheme.textMuted)

                            Chart(acct.balanceHistory) { pt in
                                LineMark(
                                    x: .value("Date", pt.date),
                                    y: .value("Balance", NSDecimalNumber(decimal: pt.balance).doubleValue)
                                )
                                .foregroundStyle(acct.type.isLiability ? DuetTheme.coral : DuetTheme.mint)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            }
                            .frame(height: 130)
                        }
                        .duetCard()
                    }

                    // Credit/APR stats
                    if acct.creditLimit != nil || acct.apr != nil {
                        HStack(spacing: 12) {
                            if let limit = acct.creditLimit {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Credit Limit")
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textMuted)
                                    Text(model.formatWhole(limit))
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(DuetTheme.textPrimary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .duetCard(padding: 13)
                            }
                            if let apr = acct.apr {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(acct.type == .savings ? "APY" : "APR")
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textMuted)
                                    Text(CurrencyFormatter.formatPercent(apr, decimals: 2))
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(acct.type == .savings ? DuetTheme.mint : DuetTheme.amber)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .duetCard(padding: 13)
                            }
                        }
                    }

                    // Recent transactions on this account
                    VStack(alignment: .leading, spacing: 10) {
                        Text("RECENT ACTIVITY (\(accountTransactions.count))")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)

                        if accountTransactions.isEmpty {
                            Text("No transactions logged on this account yet.")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                        } else {
                            ForEach(accountTransactions.prefix(12)) { tx in
                                let cat = model.category(for: tx.categoryId)
                                HStack(spacing: 10) {
                                    CategoryBadge(category: cat, size: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tx.merchant)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(DuetTheme.textPrimary)
                                        Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                                            .font(.caption2)
                                            .foregroundStyle(DuetTheme.textMuted)
                                    }
                                    Spacer()
                                    Text(tx.kind == .income
                                         ? model.formatCurrency(tx.amount, showSign: true)
                                         : model.formatCurrency(tx.amount))
                                        .font(.subheadline.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(tx.kind == .income ? DuetTheme.mint : DuetTheme.textPrimary)
                                }
                            }
                        }
                    }
                    .duetCard()

                    Button(role: .destructive) {
                        model.deleteAccount(id: acct.id)
                        dismiss()
                    } label: {
                        Label("Delete Account", systemImage: "trash")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 14).fill(DuetTheme.coral.opacity(0.14)))
                            .foregroundStyle(DuetTheme.coral)
                    }
                }
                .padding(16)
            }
        }
        .background(DuetTheme.canvas.ignoresSafeArea())
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .alert("Update Balance", isPresented: $showEditBalance) {
            TextField("New balance", text: $balanceText)
                .keyboardType(.decimalPad)
            Button("Save") {
                if let val = Decimal(string: balanceText) {
                    model.updateAccountBalance(accountId: accountId, newBalance: val)
                    DuetHaptics.success()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter the current balance to record a new net worth snapshot.")
        }
    }
}
