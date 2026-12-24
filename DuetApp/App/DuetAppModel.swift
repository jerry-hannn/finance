import Foundation
import Observation
import DuetCore

/// MainObservable application state bridging DuetCore engines & persistence to SwiftUI.
@MainActor
@Observable
public final class DuetAppModel {
    private let store: DuetStore
    public let bankSyncProvider: any BankSyncProvider

    public var data: DuetWorkspaceData
    public var activeLens: HouseholdLens = .ours
    public var selectedMonth: MonthKey = MonthKey(date: Date())
    public var isSyncingBank: Bool = false
    public var lastToastMessage: String?

    public init(
        store: DuetStore = DuetStore.loadOrPrepareOnboarding(repository: DuetRepository(fileURL: DuetRepository.defaultDocumentsURL())),
        bankSyncProvider: any BankSyncProvider = DemoPlaidSyncProvider()
    ) {
        self.store = store
        self.bankSyncProvider = bankSyncProvider
        self.data = store.data
    }

    // MARK: - Computed Analytics & Derived State

    public var profile: CoupleProfile { data.profile }

    public var unreviewedTransactions: [Transaction] {
        let excludedIds = Set(data.categories.filter(\.isExcludedFromBudget).map(\.id))
        return data.transactions
            .filter {
                !$0.isReviewed
                    && $0.kind == .expense
                    && !data.profile.isBeforeTrackingStart($0.date)
                    && !excludedIds.contains($0.categoryId)
                    && !data.profile.isTransactionMaskedForActiveViewer($0)
            }
            .sorted { $0.date > $1.date }
    }

    public func isMasked(_ transaction: Transaction) -> Bool {
        data.profile.isTransactionMaskedForActiveViewer(transaction)
    }

    public func displayMerchant(for transaction: Transaction) -> String {
        data.profile.displayMerchant(for: transaction)
    }

    public var isMySoloPrivacyEnabled: Bool {
        data.profile.hidesSoloDetails(for: data.profile.activeUserRole)
    }

    public var isPartnerSoloPrivacyEnabled: Bool {
        let other = data.profile.otherRole(from: data.profile.activeUserRole)
        return data.profile.hidesSoloDetails(for: other)
    }

    public func setMySoloPrivacy(_ enabled: Bool) {
        var updated = data.profile
        updated.setHidesSoloDetails(enabled, for: updated.activeUserRole)
        store.updateProfile(updated)
        syncFromStore()
    }

    public var balanceSummary: CoupleBalanceSummary {
        SplitEngine.computeBalanceSummary(
            transactions: data.transactions,
            settlements: data.settlements,
            profile: data.profile
        )
    }

    public var netWorthSnapshot: NetWorthSnapshot {
        FinanceAnalyticsEngine.netWorthSnapshot(accounts: data.accounts, lens: activeLens)
    }

    public var netWorthTimeline: [NetWorthPoint] {
        FinanceAnalyticsEngine.netWorthTimeline(accounts: data.accounts, lens: activeLens, monthsBack: 6)
    }

    public var budgetOverview: MonthlyBudgetOverview {
        BudgetEngine.evaluateBudgets(
            for: selectedMonth,
            budgets: data.budgets,
            categories: data.categories,
            transactions: data.transactions,
            lens: activeLens,
            profile: data.profile
        )
    }

    public var spendingPaceSeries: [SpendingPacePoint] {
        FinanceAnalyticsEngine.spendingPaceSeries(
            for: selectedMonth,
            totalBudget: budgetOverview.totalEffectiveBudget,
            transactions: data.transactions,
            categories: data.categories,
            lens: activeLens,
            profile: data.profile
        )
    }

    public var cashflowSummary: CashflowSummary {
        FinanceAnalyticsEngine.cashflowSummary(
            for: selectedMonth,
            transactions: data.transactions,
            categories: data.categories,
            lens: activeLens,
            profile: data.profile
        )
    }

    public var cashflowHistory: [CashflowSummary] {
        FinanceAnalyticsEngine.cashflowHistory(
            endingAt: selectedMonth,
            count: 6,
            transactions: data.transactions,
            categories: data.categories,
            lens: activeLens,
            profile: data.profile
        )
    }

    public var categoryBreakdown: [CategorySpendBreakdown] {
        FinanceAnalyticsEngine.categoryBreakdown(
            for: selectedMonth,
            transactions: data.transactions,
            categories: data.categories,
            lens: activeLens,
            profile: data.profile
        )
    }

    public var recurringSummary: RecurringSummary {
        RecurringEngine.summary(
            items: data.recurringItems,
            lens: activeLens,
            profile: data.profile
        )
    }

    public var portfolioSummary: PortfolioSummary {
        InvestmentEngine.portfolioSummary(
            holdings: data.holdings,
            accounts: data.accounts,
            lens: activeLens
        )
    }

    public var moneyDateReport: MoneyDateReport {
        MoneyDateEngine.generateReport(
            for: selectedMonth,
            profile: data.profile,
            accounts: data.accounts,
            transactions: data.transactions,
            settlements: data.settlements,
            categories: data.categories,
            budgets: data.budgets,
            recurring: data.recurringItems,
            goals: data.goals
        )
    }

    // MARK: - Lookups

    public func category(for id: UUID) -> FinanceCategory {
        data.categories.first(where: { $0.id == id })
            ?? FinanceCategory(id: id, name: "General", iconName: "tag.fill", colorHex: "#9CA3AF", group: .lifestyle)
    }

    public func account(for id: UUID) -> Account? {
        data.accounts.first(where: { $0.id == id })
    }

    public func computedSplit(for transaction: Transaction) -> ComputedSplit {
        SplitEngine.computeSplit(for: transaction, profile: data.profile)
    }

    public func effectiveAmount(for transaction: Transaction) -> Decimal {
        SplitEngine.effectiveAmount(for: transaction, lens: activeLens, profile: data.profile)
    }

    public func formatCurrency(_ amount: Decimal, showSign: Bool = false, compact: Bool = false) -> String {
        CurrencyFormatter.format(amount, currencyCode: data.profile.currencyCode, showSign: showSign, compact: compact)
    }

    public func formatWhole(_ amount: Decimal, showSign: Bool = false) -> String {
        CurrencyFormatter.formatWhole(amount, currencyCode: data.profile.currencyCode, showSign: showSign)
    }

    public var onLocalMutation: (() -> Void)?

    // MARK: - Mutations

    private func syncFromStore(notifySync: Bool = true) {
        data = store.data
        if notifySync {
            onLocalMutation?()
        }
    }

    public func showToast(_ message: String) {
        lastToastMessage = message
    }

    public func updateProfile(_ profile: CoupleProfile) {
        store.updateProfile(profile)
        syncFromStore()
    }

    public func resetToDemoData() {
        store.resetToDemoData()
        syncFromStore()
        showToast("Demo data loaded")
    }

    public func startFreshHousehold(
        profile: CoupleProfile,
        budgets: [BudgetItem] = [],
        seedStarterAccounts: Bool = false
    ) {
        store.startFreshBlankHousehold(
            profile: profile,
            budgets: budgets,
            seedStarterAccounts: seedStarterAccounts
        )
        syncFromStore()
        showToast("Household ready")
    }

    public func addAccount(_ account: Account) {
        store.addAccount(account)
        syncFromStore()
        showToast("Added \(account.name)")
    }

    public func updateAccountBalance(accountId: UUID, newBalance: Decimal) {
        store.updateAccountBalance(accountId: accountId, newBalance: newBalance)
        syncFromStore()
        showToast("Balance updated")
    }

    public func deleteAccount(id: UUID) {
        store.deleteAccount(id: id)
        syncFromStore()
    }

    public func addHolding(_ holding: InvestmentHolding) {
        store.addHolding(holding)
        syncFromStore()
        showToast("Added \(holding.symbol)")
    }

    public func updateHolding(_ holding: InvestmentHolding) {
        store.updateHolding(holding)
        syncFromStore()
    }

    public func deleteHolding(id: UUID) {
        store.deleteHolding(id: id)
        syncFromStore()
    }

    public func addTransaction(_ tx: Transaction, applyRules: Bool = true) {
        store.addTransaction(tx, applyRules: applyRules)
        syncFromStore()
        showToast("Logged \(tx.merchant)")
    }

    public func updateTransaction(_ tx: Transaction) {
        store.updateTransaction(tx)
        syncFromStore()
    }

    public func deleteTransaction(id: UUID) {
        store.deleteTransaction(id: id)
        syncFromStore()
    }

    public func markReviewed(id: UUID, reviewed: Bool = true) {
        store.markTransactionReviewed(id: id, reviewed: reviewed)
        syncFromStore()
    }

    public func quickUpdateSplit(transactionId: UUID, mode: SplitMode) {
        store.quickUpdateSplit(transactionId: transactionId, mode: mode)
        syncFromStore()
    }

    public func assignExpenseOwner(transactionId: UUID, ownerRole: PartnerRole) {
        store.assignExpenseOwner(transactionId: transactionId, ownerRole: ownerRole)
        syncFromStore()
    }

    public func reviewedSortableExpensesCount(in month: MonthKey? = nil) -> Int {
        let excludedIds = Set(data.categories.filter(\.isExcludedFromBudget).map(\.id))
        return data.transactions.filter { tx in
            guard tx.kind == .expense,
                  tx.isReviewed,
                  !data.profile.isBeforeTrackingStart(tx.date),
                  !excludedIds.contains(tx.categoryId),
                  !data.profile.isTransactionMaskedForActiveViewer(tx) else {
                return false
            }
            if let month {
                return DateHelpers.isSameMonth(tx.date, month: month)
            }
            return true
        }.count
    }

    @discardableResult
    public func requeueReviewedExpenses(in month: MonthKey? = nil) -> Int {
        let moved = store.requeueReviewedExpenses(in: month)
        syncFromStore()
        if moved > 0 {
            showToast("Moved \(moved) expense\(moved == 1 ? "" : "s") back to Swipe to Sort")
        }
        return moved
    }

    public func countTransactionsBefore(_ date: Date) -> Int {
        store.countTransactionsBefore(date)
    }

    public func unreviewedExpensesCountBefore(_ date: Date) -> Int {
        let cutoffDay = DateHelpers.isoDayString(for: date)
        return unreviewedTransactions.filter {
            DateHelpers.isoDayString(for: $0.date) < cutoffDay
        }.count
    }

    @discardableResult
    public func setTrackingStartDate(_ date: Date?, pruneOlderTransactions: Bool = true) -> Int {
        let dropped = store.setTrackingStartDate(date, pruneOlderTransactions: pruneOlderTransactions)
        syncFromStore()
        if let date {
            let label = date.formatted(date: .abbreviated, time: .omitted)
            if dropped > 0 {
                showToast("Dropped \(dropped) older transaction\(dropped == 1 ? "" : "s") · Starting \(label)")
            } else {
                showToast("Tracking expenses from \(label)")
            }
        } else {
            showToast("Tracking all transaction history")
        }
        return dropped
    }

    public func addReaction(transactionId: UUID, iconName: String, comment: String? = nil) {
        let reaction = PartnerReaction(partner: data.profile.activeUserRole, iconName: iconName, comment: comment)
        store.addReaction(transactionId: transactionId, reaction: reaction)
        syncFromStore()
    }

    public func recordSettlement(_ settlement: Settlement) {
        store.recordSettlement(settlement)
        syncFromStore()
        showToast("Settlement recorded")
    }

    public func deleteSettlement(id: UUID) {
        store.deleteSettlement(id: id)
        syncFromStore()
    }

    public func upsertBudget(_ item: BudgetItem) {
        store.upsertBudget(item)
        syncFromStore()
    }

    public func deleteBudget(categoryId: UUID) {
        store.deleteBudget(categoryId: categoryId)
        syncFromStore()
        showToast("Budget removed")
    }

    public func replaceBudgets(_ budgets: [BudgetItem]) {
        store.replaceBudgets(budgets)
        syncFromStore()
        showToast(budgets.isEmpty ? "Budgets cleared" : "Monthly budget saved")
    }

    public func addCategory(_ category: FinanceCategory) {
        store.addCategory(category)
        syncFromStore()
    }

    public func addRecurring(_ item: RecurringItem) {
        store.addRecurring(item)
        syncFromStore()
        showToast("Tracking \(item.name)")
    }

    public func deleteRecurring(id: UUID) {
        store.deleteRecurring(id: id)
        syncFromStore()
    }

    public func logRecurringPayment(id: UUID) {
        if let tx = store.logRecurringPayment(id: id) {
            syncFromStore()
            showToast("Logged \(tx.merchant)")
        }
    }

    public func addGoal(_ goal: FinancialGoal) {
        store.addGoal(goal)
        syncFromStore()
        showToast("Created \(goal.name)")
    }

    public func contributeToGoal(goalId: UUID, partner: PartnerRole, amount: Decimal, note: String = "") {
        store.contributeToGoal(goalId: goalId, partner: partner, amount: amount, note: note)
        syncFromStore()
        showToast("Contribution added")
    }

    public func deleteGoal(id: UUID) {
        store.deleteGoal(id: id)
        syncFromStore()
    }

    public func addRule(_ rule: TransactionRule, applyRetroactively: Bool) {
        store.addRule(rule, applyRetroactively: applyRetroactively)
        syncFromStore()
        showToast("Rule saved")
    }

    public func deleteRule(id: UUID) {
        store.deleteRule(id: id)
        syncFromStore()
    }

    public func consumeDidMigrateOnLoad() -> Bool {
        store.consumeDidMigrateOnLoad()
    }

    public func reloadFromDiskIfNeeded() {
        if store.reloadFromDiskIfNewer() {
            syncFromStore(notifySync: false)
        }
    }

    public func mergeRemoteWorkspace(_ remote: DuetWorkspaceData) {
        store.mergeRemoteWorkspace(remote)
        syncFromStore(notifySync: false)
    }

    public func adoptRemoteWorkspace(_ remote: DuetWorkspaceData) {
        store.replaceWithRemoteWorkspace(remote)
        syncFromStore(notifySync: false)
    }

    @discardableResult
    public func ingestPlaidFeed(_ feed: PlaidFeedPayload, showToastSummary: Bool = true) -> IngestionBatchReport {
        let report = store.ingestPlaidFeed(feed)
        syncFromStore(notifySync: false)
        if showToastSummary {
            var parts: [String] = []
            if report.addedCount > 0 { parts.append("+\(report.addedCount) new") }
            if report.updatedPendingCount > 0 { parts.append("\(report.updatedPendingCount) posted") }
            if report.holdingsSyncedCount > 0 { parts.append("\(report.holdingsSyncedCount) holdings") }
            if report.ignoredNoiseCount > 0 { parts.append("\(report.ignoredNoiseCount) sweeps filtered") }
            if report.autoTransferCount > 0 { parts.append("\(report.autoTransferCount) card payments") }
            if !parts.isEmpty {
                showToast("Plaid: " + parts.joined(separator: " · "))
            } else {
                showToast("All banks up to date")
            }
        }
        return report
    }

    public func convertTransactionToSettlement(hint: PotentialSettlementHint) {
        if var tx = data.transactions.first(where: { $0.id == hint.transactionId }) {
            tx.kind = .transfer
            tx.categoryId = DefaultCategories.transferId
            tx.isReviewed = true
            store.updateTransaction(tx)
        }
        let settlement = Settlement(
            date: hint.date,
            fromPartner: hint.fromPartner,
            toPartner: hint.toPartner,
            amount: hint.amount,
            method: hint.suggestedMethod,
            note: hint.merchant
        )
        store.recordSettlement(settlement)
        syncFromStore()
        showToast("Recorded settlement from bank transfer")
    }

    @discardableResult
    public func simulateApplePayTap(
        amount: Decimal,
        merchant: String,
        cardName: String? = nil,
        date: Date = Date()
    ) -> IngestionDecision {
        let decision = store.ingestApplePayTap(
            amount: amount,
            merchant: merchant,
            cardName: cardName,
            date: date,
            paidBy: data.profile.activeUserRole
        )
        syncFromStore()
        if case .accepted(let tx) = decision {
            showToast("Captured \(tx.merchant) into Swipe queue")
        }
        return decision
    }

    @discardableResult
    public func importCSVRows(
        _ rows: [CSVParsedRow],
        accountId: UUID,
        paidBy: PartnerRole,
        defaultSplitMode: SplitMode
    ) -> IngestionBatchReport {
        let report = store.importCSVRows(rows, accountId: accountId, paidBy: paidBy, defaultSplitMode: defaultSplitMode)
        syncFromStore()
        var parts = ["Imported \(report.addedCount)"]
        if report.ignoredNoiseCount > 0 { parts.append("\(report.ignoredNoiseCount) sweeps filtered") }
        if report.autoTransferCount > 0 { parts.append("\(report.autoTransferCount) card payments") }
        if report.deduplicatedCount > 0 { parts.append("\(report.deduplicatedCount) dupes skipped") }
        showToast(parts.joined(separator: " · "))
        return report
    }

    public func exportCSV() -> String {
        CSVService.exportTransactions(
            data.transactions,
            categories: data.categories,
            accounts: data.accounts,
            profile: data.profile
        )
    }

    public func connectDemoBank(institutionId: String, ownership: AccountOwnership) async {
        isSyncingBank = true
        defer { isSyncingBank = false }
        let paidBy: PartnerRole = ownership == .partnerB ? .partnerB : .partnerA
        do {
            let result = try await bankSyncProvider.simulateConnection(
                institutionId: institutionId,
                ownership: ownership,
                paidBy: paidBy,
                referenceDate: Date()
            )
            _ = store.ingestBankSyncResult(result)
            syncFromStore()
            showToast("Synced \(result.importedAccounts.first?.name ?? "account")")
        } catch {
            showToast(error.localizedDescription)
        }
    }
}
