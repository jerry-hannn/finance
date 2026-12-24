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
    @State private var selectedTransaction: DuetCore.Transaction?

    private var account: Account? {
        model.account(for: accountId)
    }

    private var accountTransactions: [DuetCore.Transaction] {
        model.data.transactions.filter { $0.accountId == accountId }
    }

    var body: some View {
        ScrollView {
            if let acct = account {
                VStack(spacing: 14) {
                    VStack(spacing: 8) {
                        SymbolBadge(
                            systemName: acct.type.iconName,
                            tint: acct.type.isLiability ? DuetTheme.coral : DuetTheme.mint,
                            size: 48
                        )
                        Text(acct.name)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("\(acct.institution) · \(acct.ownership.displayName(for: model.profile))")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)

                        Text(model.formatCurrency(acct.balance))
                            .font(.system(size: 36, weight: .bold))
                            .tracking(-0.6)
                            .monospacedDigit()
                            .foregroundStyle(acct.type.isLiability ? DuetTheme.coral : DuetTheme.textPrimary)

                        if acct.isManual {
                            Button {
                                balanceText = "\(acct.balance)"
                                showEditBalance = true
                            } label: {
                                Text("Update Balance")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(DuetTheme.canvas)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(Color.white))
                            }
                            .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .duetCard(padding: 20)

                    if acct.balanceHistory.count >= 2 {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel("Balance History")

                            Chart(acct.balanceHistory) { pt in
                                LineMark(
                                    x: .value("Date", pt.date),
                                    y: .value("Balance", NSDecimalNumber(decimal: pt.balance).doubleValue)
                                )
                                .foregroundStyle(acct.type.isLiability ? DuetTheme.coral : Color.white)
                                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            }
                            .frame(height: 125)
                        }
                        .duetCard()
                    }

                    if acct.creditLimit != nil || acct.apr != nil {
                        HStack(spacing: 10) {
                            if let limit = acct.creditLimit {
                                VStack(alignment: .leading, spacing: 3) {
                                    SectionLabel("Credit Limit")
                                    Text(model.formatWhole(limit))
                                        .font(.headline.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(DuetTheme.textPrimary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .duetCard(padding: 13)
                            }
                            if let apr = acct.apr {
                                VStack(alignment: .leading, spacing: 3) {
                                    SectionLabel(acct.type == .savings ? "APY" : "APR")
                                    Text(CurrencyFormatter.formatPercent(apr, decimals: 2))
                                        .font(.headline.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(acct.type == .savings ? DuetTheme.mint : DuetTheme.amber)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .duetCard(padding: 13)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Recent Activity (\(accountTransactions.count))")

                        if accountTransactions.isEmpty {
                            Text("No transactions yet.")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                        } else {
                            ForEach(Array(accountTransactions.prefix(25).enumerated()), id: \.element.id) { idx, tx in
                                if idx > 0 {
                                    Divider().overlay(DuetTheme.separator)
                                }
                                let masked = model.isMasked(tx)
                                let cat = model.category(for: tx.categoryId)
                                Button {
                                    selectedTransaction = tx
                                } label: {
                                    HStack(spacing: 10) {
                                        if masked {
                                            SymbolBadge(systemName: "lock.fill", tint: DuetTheme.textSecondary, size: 34)
                                        } else {
                                            CategoryBadge(category: cat, size: 34)
                                        }
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(model.displayMerchant(for: tx))
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(masked ? DuetTheme.textSecondary : DuetTheme.textPrimary)
                                                .lineLimit(1)
                                            HStack(spacing: 6) {
                                                Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                                                    .font(.caption2)
                                                    .foregroundStyle(DuetTheme.textMuted)
                                                if masked {
                                                    Text("Private")
                                                        .font(.caption2.weight(.medium))
                                                        .foregroundStyle(DuetTheme.textMuted)
                                                } else if tx.kind == .expense {
                                                    SplitModeBadge(
                                                        mode: tx.split.mode,
                                                        isReviewed: tx.isReviewed || cat.isExcludedFromBudget
                                                    )
                                                } else if tx.kind == .transfer {
                                                    Text(cat.name)
                                                        .font(.caption2.weight(.medium))
                                                        .foregroundStyle(Color(hex: cat.colorHex))
                                                }
                                            }
                                        }
                                        Spacer()
                                        Text(tx.kind == .income
                                             ? model.formatCurrency(tx.amount, showSign: true)
                                             : model.formatCurrency(tx.amount))
                                            .font(.subheadline.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(
                                                tx.kind == .income ? DuetTheme.mint
                                                    : (tx.kind == .transfer ? DuetTheme.textSecondary : DuetTheme.textPrimary)
                                            )
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .duetCard()

                    Button(role: .destructive) {
                        model.deleteAccount(id: acct.id)
                        dismiss()
                    } label: {
                        Label("Delete Account", systemImage: "trash")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DuetTheme.coral.opacity(0.12)))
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
        .sheet(item: $selectedTransaction) { tx in
            NavigationStack {
                TransactionDetailView(transaction: tx)
                    .environment(model)
            }
        }
        .alert("Update Balance", isPresented: $showEditBalance) {
            TextField("New balance", text: $balanceText)
                .keyboardType(.decimalPad)
            Button("Save") {
                if let val = Decimal(string: balanceText.replacingOccurrences(of: ",", with: "")) {
                    model.updateAccountBalance(accountId: accountId, newBalance: val)
                    DuetHaptics.success()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
