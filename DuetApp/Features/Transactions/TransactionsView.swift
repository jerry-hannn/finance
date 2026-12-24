import SwiftUI
import DuetCore

/// Full searchable, filterable Activity feed with Copilot-style swipe actions, review queue trigger,
/// auto-split rules access, and lens-accurate cost display.
struct TransactionsView: View {
    @Environment(DuetAppModel.self) private var model
    let onOpenAddExpense: () -> Void

    @State private var searchText = ""
    @State private var selectedFilter: ActivityFilter = .all
    @State private var showReviewQueue = false
    @State private var showRules = false
    @State private var selectedTransaction: DuetCore.Transaction?

    enum ActivityFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case unreviewed = "Unsorted"
        case shared = "Shared"
        case solo = "Solo"
        case income = "Income"
        case transfers = "Transfers"
        var id: String { rawValue }
    }

    private var filteredTransactions: [DuetCore.Transaction] {
        model.data.transactions.filter { tx in
            if model.activeLens == .partnerA {
                if tx.kind == .expense {
                    let split = model.computedSplit(for: tx)
                    if split.partnerAShare == 0 && tx.paidBy != .partnerA { return false }
                } else if tx.paidBy != .partnerA {
                    return false
                }
            } else if model.activeLens == .partnerB {
                if tx.kind == .expense {
                    let split = model.computedSplit(for: tx)
                    if split.partnerBShare == 0 && tx.paidBy != .partnerB { return false }
                } else if tx.paidBy != .partnerB {
                    return false
                }
            }

            switch selectedFilter {
            case .all: break
            case .unreviewed:
                let catExcluded = model.category(for: tx.categoryId).isExcludedFromBudget
                if tx.isReviewed || tx.kind != .expense || catExcluded || model.isMasked(tx) || model.profile.isBeforeTrackingStart(tx.date) { return false }
            case .shared:
                if tx.kind != .expense || !tx.split.mode.isSharedExperience { return false }
            case .solo:
                if tx.kind != .expense || !tx.isReviewed || tx.split.mode != .personal { return false }
            case .income:
                if tx.kind != .income { return false }
            case .transfers:
                if tx.kind != .transfer { return false }
            }

            if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                let q = searchText.lowercased()
                if model.isMasked(tx) {
                    // Never allow search queries to reveal hidden merchant names, notes, tags, or categories
                    if !("private solo expense".contains(q)) {
                        return false
                    }
                } else {
                    let catName = model.category(for: tx.categoryId).name.lowercased()
                    let matchesMerchant = tx.merchant.lowercased().contains(q)
                    let matchesNotes = tx.notes.lowercased().contains(q)
                    let matchesTag = tx.tags.contains { $0.lowercased().contains(q) }
                    let matchesCat = catName.contains(q)
                    if !(matchesMerchant || matchesNotes || matchesTag || matchesCat) {
                        return false
                    }
                }
            }

            return true
        }
    }

    private var groupedByDay: [(Date, [DuetCore.Transaction])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: filteredTransactions) { cal.startOfDay(for: $0.date) }
        return grouped.sorted { $0.key > $1.key }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    LensSwitcherPill(
                        lens: Binding(get: { model.activeLens }, set: { model.activeLens = $0 }),
                        profile: model.profile
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ActivityFilter.allCases) { filter in
                                let active = selectedFilter == filter
                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        selectedFilter = filter
                                    }
                                    DuetHaptics.tap()
                                } label: {
                                    HStack(spacing: 5) {
                                        Text(filter.rawValue)
                                            .font(.caption.weight(.medium))
                                        if filter == .unreviewed && !model.unreviewedTransactions.isEmpty {
                                            Text("\(model.unreviewedTransactions.count)")
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Capsule().fill(active ? DuetTheme.canvas.opacity(0.18) : DuetTheme.amber.opacity(0.2)))
                                                .foregroundStyle(active ? DuetTheme.canvas : DuetTheme.amber)
                                        }
                                    }
                                    .foregroundStyle(active ? DuetTheme.canvas : DuetTheme.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(active ? Color.white : DuetTheme.surface))
                                    .overlay(Capsule().strokeBorder(active ? .clear : DuetTheme.borderSubtle, lineWidth: 0.75))
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 10)
                .background(DuetTheme.canvas)

                List {
                    if !model.unreviewedTransactions.isEmpty && selectedFilter != .income && selectedFilter != .transfers {
                        Section {
                            Button {
                                showReviewQueue = true
                            } label: {
                                HStack(spacing: 12) {
                                    SymbolBadge(systemName: "rectangle.stack", tint: DuetTheme.amber, size: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        let count = model.unreviewedTransactions.count
                                        Text("\(count) unsorted expense\(count == 1 ? "" : "s")")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(DuetTheme.textPrimary)
                                        Text("Swipe to categorize and split")
                                            .font(.caption2)
                                            .foregroundStyle(DuetTheme.textSecondary)
                                    }
                                    Spacer()
                                    Text("Sort")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(DuetTheme.canvas)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(Color.white))
                                }
                                .padding(.vertical, 2)
                            }
                            .listRowBackground(DuetTheme.surface)
                        }
                    }

                    ForEach(groupedByDay, id: \.0) { day, txs in
                        Section {
                            ForEach(txs) { tx in
                                let isMasked = model.isMasked(tx)
                                transactionRow(tx)
                                    .listRowBackground(DuetTheme.surface)
                                    .contentShape(Rectangle())
                                    .onTapGesture { selectedTransaction = tx }
                                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                        if tx.kind == .expense && !isMasked {
                                            Button {
                                                model.assignExpenseOwner(transactionId: tx.id, ownerRole: model.profile.activeUserRole)
                                                DuetHaptics.success()
                                            } label: {
                                                Label("Myself", systemImage: "person")
                                            }
                                            .tint(DuetTheme.textSecondary)
                                        }
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        if !isMasked {
                                            Button(role: .destructive) {
                                                model.deleteTransaction(id: tx.id)
                                                DuetHaptics.warning()
                                            } label: {
                                                Label("Delete", systemImage: "trash")
                                            }

                                            if tx.kind == .expense {
                                                Button {
                                                    model.quickUpdateSplit(transactionId: tx.id, mode: .even)
                                                    DuetHaptics.success()
                                                } label: {
                                                    Label("50/50", systemImage: "equal")
                                                }
                                                .tint(DuetTheme.mint)
                                            }
                                        }
                                    }
                            }
                        } header: {
                            Text(dayHeaderTitle(for: day))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.textMuted)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(DuetTheme.canvas)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Activity")
            .searchable(text: $searchText, prompt: "Search merchants, notes, tags")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showRules = true
                    } label: {
                        Text("Rules")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showReviewQueue = true
                    } label: {
                        Image(systemName: "rectangle.stack")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(model.unreviewedTransactions.isEmpty ? DuetTheme.textSecondary : DuetTheme.amber)
                    }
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
        .sheet(isPresented: $showReviewQueue) {
            ReviewQueueView()
                .environment(model)
        }
        .sheet(isPresented: $showRules) {
            RulesView()
                .environment(model)
        }
        .sheet(item: $selectedTransaction) { tx in
            NavigationStack {
                TransactionDetailView(transaction: tx)
                    .environment(model)
            }
        }
    }

    private func transactionRow(_ tx: DuetCore.Transaction) -> some View {
        let masked = model.isMasked(tx)
        let cat = model.category(for: tx.categoryId)
        let payer = model.profile.partner(for: tx.paidBy)
        let displayedAmount = tx.kind == .transfer ? tx.amount : model.effectiveAmount(for: tx)

        return HStack(spacing: 12) {
            if masked {
                SymbolBadge(systemName: "lock.fill", tint: DuetTheme.textSecondary, size: 38)
            } else {
                CategoryBadge(category: cat, size: 38)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(model.displayMerchant(for: tx))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(masked ? DuetTheme.textSecondary : DuetTheme.textPrimary)
                        .lineLimit(1)
                    if !masked && !tx.reactions.isEmpty {
                        Image(systemName: "bubble.left.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }

                HStack(spacing: 6) {
                    Text(payer.name)
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                    if masked {
                        Text("Private")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(DuetTheme.textMuted)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(DuetTheme.surfaceElevated))
                    } else if tx.kind == .expense {
                        SplitModeBadge(
                            mode: tx.split.mode,
                            isReviewed: tx.isReviewed || cat.isExcludedFromBudget
                        )
                    } else if tx.kind == .transfer {
                        Text(cat.name)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Color(hex: cat.colorHex))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Color(hex: cat.colorHex).opacity(0.14)))
                    }
                    if tx.isPending && !masked {
                        Text("Pending")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(tx.kind == .income
                     ? model.formatCurrency(displayedAmount, showSign: true)
                     : model.formatCurrency(displayedAmount))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(
                        tx.kind == .income ? DuetTheme.mint
                            : (tx.kind == .transfer ? DuetTheme.textSecondary : DuetTheme.textPrimary)
                    )

                if model.activeLens != .ours && tx.kind == .expense && displayedAmount != tx.amount {
                    Text("of \(model.formatCurrency(tx.amount))")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textMuted)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func dayHeaderTitle(for date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}
