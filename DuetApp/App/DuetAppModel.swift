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
        store: DuetStore = DuetStore.loadOrSeedDemo(repository: DuetRepository(fileURL: DuetRepository.defaultDocumentsURL())),
        bankSyncProvider: any BankSyncProvider = DemoPlaidSyncProvider()
    ) {
        self.store = store
        self.bankSyncProvider = bankSyncProvider
        self.data = store.data
    }

    // MARK: - Computed Analytics & Derived State

    public var profile: CoupleProfile { data.profile }

    public var unreviewedTransactions: [Transaction] {
        data.transactions
            .filter { !$0.isReviewed && $0.kind == .expense }
            .sorted { $0.date > $1.date }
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
            ?? FinanceCategory(id: id, name: "General", emoji: "✨", colorHex: "#94A3B8", group: .lifestyle)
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

    // MARK: - Mutations

    private func syncFromStore() {
        data = store.data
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
        showToast("Loaded demo couple data ✨")
    }

    public func startFreshHousehold(profile: CoupleProfile) {
        store.startFreshBlankHousehold(profile: profile)
        syncFromStore()
        showToast("Fresh household ready! Add your accounts & expenses 🚀")
    }

    public func addAccount(_ account: Account) {
        store.addAccount(account)
        syncFromStore()
        showToast("Added \(account.name)")
    }

    public func updateAccountBalance(accountId: UUID, newBalance: Decimal) {
        store.updateAccountBalance(accountId: accountId, newBalance: newBalance)
        syncFromStore()
        showToast("Balance updated ✨")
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

    public func addReaction(transactionId: UUID, emoji: String, comment: String? = nil) {
        let reaction = PartnerReaction(partner: data.profile.activeUserRole, emoji: emoji, comment: comment)
        store.addReaction(transactionId: transactionId, reaction: reaction)
        syncFromStore()
    }

    public func recordSettlement(_ settlement: Settlement) {
        store.recordSettlement(settlement)
        syncFromStore()
        showToast("Tab updated! 💸")
    }

    public func deleteSettlement(id: UUID) {
        store.deleteSettlement(id: id)
        syncFromStore()
    }

    public func upsertBudget(_ item: BudgetItem) {
        store.upsertBudget(item)
        syncFromStore()
    }

    public func addCategory(_ category: FinanceCategory) {
        store.addCategory(category)
        syncFromStore()
    }

    public func addRecurring(_ item: RecurringItem) {
        store.addRecurring(item)
        syncFromStore()
        showToast("Tracking \(item.name) 🔁")
    }

    public func deleteRecurring(id: UUID) {
        store.deleteRecurring(id: id)
        syncFromStore()
    }

    public func logRecurringPayment(id: UUID) {
        if let tx = store.logRecurringPayment(id: id) {
            syncFromStore()
            showToast("Logged \(tx.merchant) ✨")
        }
    }

    public func addGoal(_ goal: FinancialGoal) {
        store.addGoal(goal)
        syncFromStore()
        showToast("Goal created \(goal.emoji)")
    }

    public func contributeToGoal(goalId: UUID, partner: PartnerRole, amount: Decimal, note: String = "") {
        store.contributeToGoal(goalId: goalId, partner: partner, amount: amount, note: note)
        syncFromStore()
        showToast("Contribution added 🚀")
    }

    public func deleteGoal(id: UUID) {
        store.deleteGoal(id: id)
        syncFromStore()
    }

    public func addRule(_ rule: TransactionRule, applyRetroactively: Bool) {
        store.addRule(rule, applyRetroactively: applyRetroactively)
        syncFromStore()
        showToast("Rule saved ⚡️")
    }

    public func deleteRule(id: UUID) {
        store.deleteRule(id: id)
        syncFromStore()
    }

    public func importCSVRows(
        _ rows: [CSVParsedRow],
        accountId: UUID,
        paidBy: PartnerRole,
        defaultSplitMode: SplitMode
    ) -> Int {
        let count = store.importCSVRows(rows, accountId: accountId, paidBy: paidBy, defaultSplitMode: defaultSplitMode)
        syncFromStore()
        showToast("Imported \(count) transactions 📥")
        return count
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
            store.ingestBankSyncResult(result)
            syncFromStore()
            showToast("Synced \(result.importedAccounts.first?.name ?? "account") ✨")
        } catch {
            showToast(error.localizedDescription)
        }
    }
}
