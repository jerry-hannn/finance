import SwiftUI
import DuetCore
#if canImport(UIKit)
import UIKit
#endif

/// Dedicated Split Hub with live running tab, contribution ratio bar, Fair Split indicator,
/// itemized receipt builder, and one-tap settle-up.
struct SplitHubView: View {
    @Environment(DuetAppModel.self) private var model
    let onOpenAddExpense: () -> Void

    @State private var showSettleSheet = false
    @State private var showQuickReceiptSplit = false
    @State private var showReviewQueue = false
    @State private var selectedTransaction: DuetCore.Transaction?
    @State private var filterMode: SplitFeedFilter = .unsettled

    enum SplitFeedFilter: String, CaseIterable, Identifiable {
        case unsettled = "Open"
        case allShared = "All Shared"
        case treats = "Treats"
        case settlements = "Settled"
        var id: String { rawValue }
    }

    private var sharedTransactions: [DuetCore.Transaction] {
        model.data.transactions.filter { tx in
            guard tx.kind == .expense else { return false }
            switch filterMode {
            case .unsettled:
                return tx.split.mode != .personal && tx.split.mode != .treat && !tx.split.isSettled
            case .allShared:
                return tx.split.mode.isSharedExperience
            case .treats:
                return tx.split.mode == .treat
            case .settlements:
                return false
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    heroBalanceCard

                    fairSplitRatioRow

                    quickActionsRow

                    Picker("Filter", selection: $filterMode) {
                        ForEach(SplitFeedFilter.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)

                    if filterMode == .settlements {
                        settlementsListSection
                    } else {
                        sharedTransactionsSection
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Split")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onOpenAddExpense()
                    } label: {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                    }
                }
            }
        }
        .sheet(isPresented: $showSettleSheet) {
            SettleUpSheet()
                .environment(model)
        }
        .sheet(isPresented: $showQuickReceiptSplit) {
            AddTransactionSheet(initialSplitMode: .itemizedReceipt)
                .environment(model)
        }
        .sheet(isPresented: $showReviewQueue) {
            ReviewQueueView()
                .environment(model)
        }
        .sheet(item: $selectedTransaction) { tx in
            NavigationStack {
                TransactionDetailView(transaction: tx)
                    .environment(model)
            }
        }
    }

    // MARK: - Hero Balance Card

    private var heroBalanceCard: some View {
        let summary = model.balanceSummary
        let totalPaid = summary.partnerAPaidShared + summary.partnerBPaidShared
        let ratioA: Double = totalPaid > 0
            ? NSDecimalNumber(decimal: summary.partnerAPaidShared).doubleValue / NSDecimalNumber(decimal: totalPaid).doubleValue
            : 0.5

        return VStack(spacing: 16) {
            VStack(spacing: 6) {
                SectionLabel("Running Balance")

                if summary.isAllSquare {
                    Text("All Settled")
                        .font(.system(size: 32, weight: .semibold))
                        .tracking(-0.5)
                        .foregroundStyle(DuetTheme.mint)
                    Text("Zero balance owed between partners")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                } else if let debtor = summary.debtor, let creditor = summary.creditor {
                    let debtorP = model.profile.partner(for: debtor)
                    let creditorP = model.profile.partner(for: creditor)
                    Text(model.formatCurrency(summary.amountOwed))
                        .font(.system(size: 38, weight: .bold))
                        .tracking(-0.8)
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                    HStack(spacing: 8) {
                        PartnerChip(partner: debtorP, compact: true)
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DuetTheme.textMuted)
                        PartnerChip(partner: creditorP, compact: true)
                    }
                }
            }

            // Minimal contribution bar
            VStack(spacing: 6) {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        Capsule()
                            .fill(Color(hex: model.profile.partnerA.accentHex))
                            .frame(width: max(10, geo.size.width * ratioA))
                        Capsule()
                            .fill(Color(hex: model.profile.partnerB.accentHex))
                    }
                }
                .frame(height: 6)

                HStack {
                    Text("\(model.profile.partnerA.name) paid \(model.formatWhole(summary.partnerAPaidShared))")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                    Spacer()
                    Text("\(model.profile.partnerB.name) paid \(model.formatWhole(summary.partnerBPaidShared))")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
            }

            HStack(spacing: 10) {
                Button {
                    DuetHaptics.medium()
                    showSettleSheet = true
                } label: {
                    Text("Settle Up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.canvas)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
                }

                Button {
                    let msg = SplitEngine.settleUpMessage(summary: summary, profile: model.profile)
                    #if canImport(UIKit)
                    UIPasteboard.general.string = msg
                    #endif
                    DuetHaptics.success()
                    model.showToast("Copied summary")
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DuetTheme.surfaceElevated))
                }
            }
        }
        .duetCard(padding: 18)
    }

    // MARK: - Fair Split Ratio Info

    private var fairSplitRatioRow: some View {
        let pctA = Int((model.profile.partnerAIncomeRatio * 100).rounded())
        let pctB = 100 - pctA
        return HStack(spacing: 12) {
            SymbolBadge(systemName: "percent", tint: DuetTheme.cyan, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Fair Split · \(model.profile.partnerA.name) \(pctA)% / \(model.profile.partnerB.name) \(pctB)%")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text("Prorated automatically from monthly take-home income")
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textSecondary)
            }
            Spacer()
        }
        .duetCard(padding: 12)
    }

    // MARK: - Quick Actions

    private var quickActionsRow: some View {
        let pendingCount = model.unreviewedTransactions.count
        return HStack(spacing: 10) {
            Button {
                DuetHaptics.medium()
                showReviewQueue = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "rectangle.stack")
                        .font(.caption.weight(.semibold))
                    Text(pendingCount > 0 ? "Swipe to Sort (\(pendingCount))" : "Swipe to Sort")
                        .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(pendingCount > 0 ? DuetTheme.mint : DuetTheme.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(DuetTheme.surface)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                )
            }

            Button {
                DuetHaptics.tap()
                showQuickReceiptSplit = true
            } label: {
                Label("Itemize Receipt", systemImage: "list.bullet.rectangle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(DuetTheme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(DuetTheme.surface)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                    )
            }
        }
    }

    // MARK: - Shared Transactions Feed

    private var sharedTransactionsSection: some View {
        VStack(spacing: 0) {
            if sharedTransactions.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.title2)
                        .foregroundStyle(DuetTheme.textMuted)
                    Text("No expenses here")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Shared expenses and itemized receipts appear here.")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .duetCard(padding: 28)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(sharedTransactions.enumerated()), id: \.element.id) { idx, tx in
                        if idx > 0 {
                            Divider().overlay(DuetTheme.separator).padding(.leading, 62)
                        }
                        let cat = model.category(for: tx.categoryId)
                        let split = model.computedSplit(for: tx)
                        let payer = model.profile.partner(for: tx.paidBy)

                        Button {
                            selectedTransaction = tx
                        } label: {
                            HStack(spacing: 12) {
                                CategoryBadge(category: cat, size: 38)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(tx.merchant)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(DuetTheme.textPrimary)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text("\(payer.name) paid \(model.formatCurrency(tx.amount))")
                                            .font(.caption2)
                                            .foregroundStyle(DuetTheme.textSecondary)
                                        SplitModeBadge(mode: tx.split.mode)
                                    }
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    if tx.split.mode == .treat {
                                        Text("Treat")
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(DuetTheme.coral)
                                    } else if let debtor = split.debtor {
                                        let debtorName = model.profile.partner(for: debtor).name
                                        Text("\(debtorName) owes")
                                            .font(.caption2)
                                            .foregroundStyle(DuetTheme.textMuted)
                                        Text(model.formatCurrency(split.owedAmount))
                                            .font(.subheadline.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(DuetTheme.mint)
                                    } else {
                                        Text("Settled")
                                            .font(.caption)
                                            .foregroundStyle(DuetTheme.textMuted)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                        .fill(DuetTheme.surface)
                        .overlay(RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                )
            }
        }
    }

    // MARK: - Settlements History

    private var settlementsListSection: some View {
        VStack(spacing: 0) {
            if model.data.settlements.isEmpty {
                Text("No settlements recorded yet.")
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .duetCard(padding: 24)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.data.settlements.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 {
                            Divider().overlay(DuetTheme.separator).padding(.leading, 62)
                        }
                        let fromP = model.profile.partner(for: item.fromPartner)
                        let toP = model.profile.partner(for: item.toPartner)
                        HStack(spacing: 12) {
                            SymbolBadge(systemName: item.method.iconName, tint: DuetTheme.mint, size: 36)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(fromP.name) to \(toP.name)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("\(item.method.rawValue) · \(item.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption2)
                                    .foregroundStyle(DuetTheme.textSecondary)
                                if !item.note.isEmpty {
                                    Text(item.note)
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textMuted)
                                }
                            }

                            Spacer()

                            Text(model.formatCurrency(item.amount))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(DuetTheme.mint)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .contextMenu {
                            Button(role: .destructive) {
                                model.deleteSettlement(id: item.id)
                            } label: {
                                Label("Delete Settlement", systemImage: "trash")
                            }
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                        .fill(DuetTheme.surface)
                        .overlay(RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                )
            }
        }
    }
}
