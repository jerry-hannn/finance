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
        case unreviewed = "To Review"
        case shared = "Shared"
        case solo = "Solo"
        case income = "Income"
        var id: String { rawValue }
    }

    private var filteredTransactions: [DuetCore.Transaction] {
        model.data.transactions.filter { tx in
            // Lens filter: hide pure solo transactions of the other partner
            if model.activeLens == .partnerA && tx.kind == .expense {
                let split = model.computedSplit(for: tx)
                if split.partnerAShare == 0 && tx.paidBy != .partnerA { return false }
            } else if model.activeLens == .partnerB && tx.kind == .expense {
                let split = model.computedSplit(for: tx)
                if split.partnerBShare == 0 && tx.paidBy != .partnerB { return false }
            }

            switch selectedFilter {
            case .all: break
            case .unreviewed:
                if tx.isReviewed || tx.kind != .expense { return false }
            case .shared:
                if tx.kind != .expense || !tx.split.mode.isSharedExperience { return false }
            case .solo:
                if tx.kind != .expense || tx.split.mode != .personal { return false }
            case .income:
                if tx.kind != .income { return false }
            }

            if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                let q = searchText.lowercased()
                let catName = model.category(for: tx.categoryId).name.lowercased()
                let matchesMerchant = tx.merchant.lowercased().contains(q)
                let matchesNotes = tx.notes.lowercased().contains(q)
                let matchesTag = tx.tags.contains { $0.lowercased().contains(q) }
                let matchesCat = catName.contains(q)
                if !(matchesMerchant || matchesNotes || matchesTag || matchesCat) {
                    return false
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
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        selectedFilter = filter
                                    }
                                    DuetHaptics.tap()
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(filter.rawValue)
                                            .font(.caption.weight(.semibold))
                                        if filter == .unreviewed && !model.unreviewedTransactions.isEmpty {
                                            Text("\(model.unreviewedTransactions.count)")
                                                .font(.caption2.weight(.bold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Capsule().fill(DuetTheme.amber))
                                                .foregroundStyle(DuetTheme.canvas)
                                        }
                                    }
                                    .foregroundStyle(active ? DuetTheme.canvas : DuetTheme.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(active ? DuetTheme.mint : DuetTheme.surfaceElevated))
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                .background(DuetTheme.canvas)

                List {
                    if !model.unreviewedTransactions.isEmpty && selectedFilter != .income {
                        Section {
                            Button {
                                showReviewQueue = true
                            } label: {
                                HStack(spacing: 12) {
                                    Text("⚡️")
                                        .font(.title3)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Swipe-Review \(model.unreviewedTransactions.count) items")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(DuetTheme.textPrimary)
                                        Text("Quickly approve categories & split modes")
                                            .font(.caption2)
                                            .foregroundStyle(DuetTheme.textSecondary)
                                    }
                                    Spacer()
                                    Text("Start")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(DuetTheme.canvas)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(DuetTheme.amber))
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(DuetTheme.surface)
                        }
                    }

                    ForEach(groupedByDay, id: \.0) { day, txs in
                        Section {
                            ForEach(txs) { tx in
                                transactionRow(tx)
                                    .listRowBackground(DuetTheme.surface)
                                    .contentShape(Rectangle())
                                    .onTapGesture { selectedTransaction = tx }
                                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                        Button {
                                            model.markReviewed(id: tx.id, reviewed: !tx.isReviewed)
                                            DuetHaptics.success()
                                        } label: {
                                            Label(tx.isReviewed ? "Unreview" : "Review", systemImage: "checkmark.circle.fill")
                                        }
                                        .tint(DuetTheme.mint)

                                        if tx.kind == .expense {
                                            Button {
                                                model.quickUpdateSplit(transactionId: tx.id, mode: .even)
                                                DuetHaptics.tap()
                                            } label: {
                                                Label("50/50", systemImage: "equal.circle.fill")
                                            }
                                            .tint(DuetTheme.cyan)
                                        }
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            model.deleteTransaction(id: tx.id)
                                            DuetHaptics.warning()
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                        } header: {
                            Text(dayHeaderTitle(for: day))
                                .font(.caption.weight(.bold))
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
            .searchable(text: $searchText, prompt: "Search merchants, notes, tags...")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showRules = true
                    } label: {
                        Label("Rules", systemImage: "wand.and.stars")
                            .font(.subheadline)
                            .foregroundStyle(DuetTheme.lilac)
                    }
                }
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
        let cat = model.category(for: tx.categoryId)
        let payer = model.profile.partner(for: tx.paidBy)
        let displayedAmount = model.effectiveAmount(for: tx)

        return HStack(spacing: 12) {
            ZStack(alignment: .topTrailing) {
                CategoryBadge(category: cat, size: 40)
                if !tx.isReviewed && tx.kind == .expense {
                    Circle()
                        .fill(DuetTheme.amber)
                        .frame(width: 9, height: 9)
                        .offset(x: 1, y: -1)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(tx.merchant)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                        .lineLimit(1)
                    if !tx.reactions.isEmpty {
                        Text(tx.reactions.map(\.emoji).joined())
                            .font(.caption2)
                    }
                }

                HStack(spacing: 6) {
                    Text("\(payer.emoji) \(payer.name)")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                    if tx.kind == .expense {
                        SplitModeBadge(mode: tx.split.mode)
                    }
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(tx.kind == .income
                     ? model.formatCurrency(displayedAmount, showSign: true)
                     : model.formatCurrency(displayedAmount))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(tx.kind == .income ? DuetTheme.mint : DuetTheme.textPrimary)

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
