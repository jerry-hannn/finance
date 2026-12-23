import SwiftUI
import DuetCore
#if canImport(UIKit)
import UIKit
#endif

/// Dedicated Split Hub showcasing Duet's superior expense splitting:
/// Live running tab, tug-of-war ratio bar, Fair Split indicator, itemized receipt builder, and one-tap settle-up.
struct SplitHubView: View {
    @Environment(DuetAppModel.self) private var model
    let onOpenAddExpense: () -> Void

    @State private var showSettleSheet = false
    @State private var showQuickReceiptSplit = false
    @State private var selectedTransaction: DuetCore.Transaction?
    @State private var filterMode: SplitFeedFilter = .unsettled

    enum SplitFeedFilter: String, CaseIterable, Identifiable {
        case unsettled = "Unsettled"
        case allShared = "All Shared"
        case treats = "Treats ✨"
        case settlements = "Settle-Ups"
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
                VStack(spacing: 16) {
                    heroBalanceCard

                    fairSplitRatioBanner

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
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Split Tab")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onOpenAddExpense()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(DuetTheme.mint)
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
                Text("LIVE COUPLE TAB")
                    .font(.caption2.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(DuetTheme.textMuted)

                if summary.isAllSquare {
                    Text("All Square ✨")
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .foregroundStyle(DuetTheme.mint)
                    Text("No one owes anything right now.")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                } else if let debtor = summary.debtor, let creditor = summary.creditor {
                    let debtorP = model.profile.partner(for: debtor)
                    let creditorP = model.profile.partner(for: creditor)
                    Text(model.formatCurrency(summary.amountOwed))
                        .font(.system(size: 40, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                    HStack(spacing: 6) {
                        PartnerChip(partner: debtorP, compact: true)
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(DuetTheme.textMuted)
                        PartnerChip(partner: creditorP, compact: true)
                    }
                }
            }

            // Visual shared-spend contribution bar
            VStack(spacing: 6) {
                GeometryReader { geo in
                    HStack(spacing: 3) {
                        Capsule()
                            .fill(Color(hex: model.profile.partnerA.accentHex))
                            .frame(width: max(12, geo.size.width * ratioA))
                        Capsule()
                            .fill(Color(hex: model.profile.partnerB.accentHex))
                    }
                }
                .frame(height: 9)

                HStack {
                    Text("\(model.profile.partnerA.emoji) \(model.profile.partnerA.name) fronted \(model.formatWhole(summary.partnerAPaidShared))")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                    Spacer()
                    Text("\(model.profile.partnerB.emoji) \(model.profile.partnerB.name) fronted \(model.formatWhole(summary.partnerBPaidShared))")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
            }

            HStack(spacing: 10) {
                Button {
                    DuetHaptics.medium()
                    showSettleSheet = true
                } label: {
                    Label("Settle Up", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DuetTheme.canvas)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(DuetTheme.mint))
                }

                Button {
                    let msg = SplitEngine.settleUpMessage(summary: summary, profile: model.profile)
                    #if canImport(UIKit)
                    UIPasteboard.general.string = msg
                    #endif
                    DuetHaptics.success()
                    model.showToast("Copied settle-up message 📋")
                } label: {
                    Label("Nudge", systemImage: "doc.on.doc.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(DuetTheme.surfaceElevated))
                }
            }
        }
        .duetCard(glow: summary.isAllSquare ? DuetTheme.mint : DuetTheme.lilac)
    }

    // MARK: - Fair Split Ratio Info

    private var fairSplitRatioBanner: some View {
        let pctA = Int((model.profile.partnerAIncomeRatio * 100).rounded())
        let pctB = 100 - pctA
        return HStack(spacing: 12) {
            Text("💫")
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Fair Split Ratio: \(model.profile.partnerA.name) \(pctA)% • \(model.profile.partnerB.name) \(pctB)%")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text("Auto-calculated from monthly take-home incomes • Zero awkward math")
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textSecondary)
            }
            Spacer()
        }
        .duetCard(glow: DuetTheme.cyan, padding: 12)
    }

    // MARK: - Quick Actions

    private var quickActionsRow: some View {
        HStack(spacing: 12) {
            Button {
                DuetHaptics.tap()
                onOpenAddExpense()
            } label: {
                HStack(spacing: 8) {
                    Text("⚖️")
                    Text("Quick Split")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(DuetTheme.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(DuetTheme.surfaceElevated))
            }

            Button {
                DuetHaptics.tap()
                showQuickReceiptSplit = true
            } label: {
                HStack(spacing: 8) {
                    Text("🧾")
                    Text("Split Receipt")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(DuetTheme.amber)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(DuetTheme.amber.opacity(0.14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DuetTheme.amber.opacity(0.3), lineWidth: 1))
                )
            }
        }
    }

    // MARK: - Shared Transactions Feed

    private var sharedTransactionsSection: some View {
        VStack(spacing: 10) {
            if sharedTransactions.isEmpty {
                VStack(spacing: 8) {
                    Text("✨")
                        .font(.largeTitle)
                    Text("Nothing here yet")
                        .font(.headline)
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Log a shared dinner, rent, or itemized grocery receipt to split it cleanly.")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .duetCard(padding: 28)
            } else {
                ForEach(sharedTransactions) { tx in
                    let cat = model.category(for: tx.categoryId)
                    let split = model.computedSplit(for: tx)
                    let payer = model.profile.partner(for: tx.paidBy)

                    Button {
                        selectedTransaction = tx
                    } label: {
                        HStack(spacing: 12) {
                            CategoryBadge(category: cat, size: 40)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(tx.merchant)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text("\(payer.emoji) \(payer.name) paid \(model.formatCurrency(tx.amount))")
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textSecondary)
                                    SplitModeBadge(mode: tx.split.mode)
                                }
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                if tx.split.mode == .treat {
                                    Text("Treat ✨")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(DuetTheme.coral)
                                } else if let debtor = split.debtor {
                                    let debtorName = model.profile.partner(for: debtor).name
                                    Text("\(debtorName) owes")
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textMuted)
                                    Text(model.formatCurrency(split.owedAmount))
                                        .font(.subheadline.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(DuetTheme.mint)
                                } else {
                                    Text("Settled")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(DuetTheme.textMuted)
                                }
                            }
                        }
                        .duetCard(padding: 13)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Settlements History

    private var settlementsListSection: some View {
        VStack(spacing: 10) {
            if model.data.settlements.isEmpty {
                Text("No settlements recorded yet.")
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .duetCard(padding: 24)
            } else {
                ForEach(model.data.settlements) { item in
                    let fromP = model.profile.partner(for: item.fromPartner)
                    let toP = model.profile.partner(for: item.toPartner)
                    HStack(spacing: 12) {
                        Text(item.method.emoji)
                            .font(.title3)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(DuetTheme.mint.opacity(0.15)))

                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(fromP.name) → \(toP.name)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("\(item.method.rawValue) • \(item.date.formatted(date: .abbreviated, time: .omitted))")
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
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(DuetTheme.mint)
                    }
                    .duetCard(padding: 13)
                    .contextMenu {
                        Button(role: .destructive) {
                            model.deleteSettlement(id: item.id)
                        } label: {
                            Label("Delete Settlement", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }
}
