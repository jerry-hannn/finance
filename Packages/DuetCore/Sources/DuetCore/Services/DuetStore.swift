import Foundation

/// Complete serializable state of a Duet couple household.
public struct DuetWorkspaceData: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var profile: CoupleProfile
    public var accounts: [Account]
    public var holdings: [InvestmentHolding]
    public var categories: [FinanceCategory]
    public var transactions: [Transaction]
    public var settlements: [Settlement]
    public var budgets: [BudgetItem]
    public var recurringItems: [RecurringItem]
    public var goals: [FinancialGoal]
    public var rules: [TransactionRule]

    public init(
        schemaVersion: Int = 1,
        profile: CoupleProfile = CoupleProfile(),
        accounts: [Account] = [],
        holdings: [InvestmentHolding] = [],
        categories: [FinanceCategory] = DefaultCategories.all,
        transactions: [Transaction] = [],
        settlements: [Settlement] = [],
        budgets: [BudgetItem] = [],
        recurringItems: [RecurringItem] = [],
        goals: [FinancialGoal] = [],
        rules: [TransactionRule] = []
    ) {
        self.schemaVersion = schemaVersion
        self.profile = profile
        self.accounts = accounts
        self.holdings = holdings
        self.categories = categories
        self.transactions = transactions
        self.settlements = settlements
        self.budgets = budgets
        self.recurringItems = recurringItems
        self.goals = goals
        self.rules = rules
    }
}

/// Atomic local JSON persistence repository (no cloud lock-in, instant offline-first performance).
public final class DuetRepository: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultDocumentsURL() -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("duet_workspace_v1.json")
    }

    public func save(_ data: DuetWorkspaceData) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(data)
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try encoded.write(to: fileURL, options: [.atomic])
    }

    public func load() throws -> DuetWorkspaceData? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        let raw = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(DuetWorkspaceData.self, from: raw)
    }

    public func deleteStore() throws {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}

/// High-level state manager encapsulating all CRUD mutations, rule evaluation,
/// account balance reconciliation, and persistence.
public final class DuetStore {
    public private(set) var data: DuetWorkspaceData
    private let repository: DuetRepository?

    public init(data: DuetWorkspaceData, repository: DuetRepository? = nil) {
        self.data = data
        self.repository = repository
    }

    public static func loadOrSeedDemo(repository: DuetRepository? = nil, referenceDate: Date = Date()) -> DuetStore {
        if let repo = repository, let loaded = try? repo.load() {
            return DuetStore(data: loaded, repository: repo)
        }
        let seeded = DemoDataFactory.makeDemoWorkspace(referenceDate: referenceDate)
        let store = DuetStore(data: seeded, repository: repository)
        store.persistIfNeeded()
        return store
    }

    public func persistIfNeeded() {
        try? repository?.save(data)
    }

    // MARK: - Profile & Household

    public func updateProfile(_ profile: CoupleProfile) {
        data.profile = profile
        persistIfNeeded()
    }

    public func resetToDemoData(referenceDate: Date = Date()) {
        data = DemoDataFactory.makeDemoWorkspace(referenceDate: referenceDate)
        persistIfNeeded()
    }

    public func startFreshBlankHousehold(profile: CoupleProfile) {
        var cleanProfile = profile
        cleanProfile.hasCompletedOnboarding = true
        let defaultBudgets: [BudgetItem] = [
            BudgetItem(categoryId: DefaultCategories.rentId, monthlyLimit: 2400),
            BudgetItem(categoryId: DefaultCategories.groceriesId, monthlyLimit: 600, rolloverEnabled: true),
            BudgetItem(categoryId: DefaultCategories.diningId, monthlyLimit: 400),
            BudgetItem(categoryId: DefaultCategories.coffeeId, monthlyLimit: 120),
            BudgetItem(categoryId: DefaultCategories.dateNightId, monthlyLimit: 250, rolloverEnabled: true),
            BudgetItem(categoryId: DefaultCategories.subscriptionsId, monthlyLimit: 100),
            BudgetItem(categoryId: DefaultCategories.transitId, monthlyLimit: 200),
            BudgetItem(categoryId: DefaultCategories.shoppingId, monthlyLimit: 300),
            BudgetItem(categoryId: DefaultCategories.wellnessId, monthlyLimit: 150)
        ]
        data = DuetWorkspaceData(
            profile: cleanProfile,
            accounts: [
                Account(
                    name: "\(cleanProfile.partnerA.name)'s Checking",
                    institution: "Manual Bank",
                    type: .checking,
                    ownership: .partnerA,
                    balance: 2500
                ),
                Account(
                    name: "\(cleanProfile.partnerB.name)'s Checking",
                    institution: "Manual Bank",
                    type: .checking,
                    ownership: .partnerB,
                    balance: 2500
                )
            ],
            categories: DefaultCategories.all,
            budgets: defaultBudgets
        )
        persistIfNeeded()
    }

    // MARK: - Accounts & Investments

    public func addAccount(_ account: Account) {
        data.accounts.append(account)
        persistIfNeeded()
    }

    public func updateAccount(_ account: Account) {
        guard let idx = data.accounts.firstIndex(where: { $0.id == account.id }) else { return }
        data.accounts[idx] = account
        persistIfNeeded()
    }

    public func updateAccountBalance(accountId: UUID, newBalance: Decimal, at date: Date = Date()) {
        guard let idx = data.accounts.firstIndex(where: { $0.id == accountId }) else { return }
        data.accounts[idx].balance = newBalance
        data.accounts[idx].lastSyncedAt = date
        data.accounts[idx].balanceHistory.append(BalanceSnapshot(date: date, balance: newBalance))
        data.accounts[idx].balanceHistory.sort { $0.date < $1.date }
        persistIfNeeded()
    }

    public func deleteAccount(id: UUID) {
        data.accounts.removeAll { $0.id == id }
        data.holdings.removeAll { $0.accountId == id }
        persistIfNeeded()
    }

    public func addHolding(_ holding: InvestmentHolding) {
        data.holdings.append(holding)
        syncInvestmentAccountBalance(accountId: holding.accountId)
        persistIfNeeded()
    }

    public func updateHolding(_ holding: InvestmentHolding) {
        guard let idx = data.holdings.firstIndex(where: { $0.id == holding.id }) else { return }
        data.holdings[idx] = holding
        syncInvestmentAccountBalance(accountId: holding.accountId)
        persistIfNeeded()
    }

    public func deleteHolding(id: UUID) {
        let acctId = data.holdings.first(where: { $0.id == id })?.accountId
        data.holdings.removeAll { $0.id == id }
        if let acctId { syncInvestmentAccountBalance(accountId: acctId) }
        persistIfNeeded()
    }

    private func syncInvestmentAccountBalance(accountId: UUID) {
        let acctHoldings = data.holdings.filter { $0.accountId == accountId }
        guard !acctHoldings.isEmpty,
              let idx = data.accounts.firstIndex(where: { $0.id == accountId }) else { return }
        let total = acctHoldings.reduce(Decimal(0)) { $0 + $1.marketValue }
        data.accounts[idx].balance = CurrencyFormatter.roundCents(total)
        data.accounts[idx].lastSyncedAt = Date()
    }

    // MARK: - Transactions & Reviews

    public func addTransaction(_ transaction: Transaction, applyRules: Bool = true, adjustAccountBalance: Bool = true) {
        let finalTx = applyRules ? RulesEngine.apply(rules: data.rules, to: transaction) : transaction
        data.transactions.insert(finalTx, at: 0)
        data.transactions.sort { $0.date > $1.date }

        if adjustAccountBalance {
            applyBalanceDelta(for: finalTx, multiplier: 1)
        }
        persistIfNeeded()
    }

    public func updateTransaction(_ transaction: Transaction) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == transaction.id }) else { return }
        let oldTx = data.transactions[idx]
        applyBalanceDelta(for: oldTx, multiplier: -1)
        data.transactions[idx] = transaction
        applyBalanceDelta(for: transaction, multiplier: 1)
        data.transactions.sort { $0.date > $1.date }
        persistIfNeeded()
    }

    public func deleteTransaction(id: UUID) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == id }) else { return }
        let removed = data.transactions.remove(at: idx)
        applyBalanceDelta(for: removed, multiplier: -1)
        persistIfNeeded()
    }

    public func markTransactionReviewed(id: UUID, reviewed: Bool = true) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == id }) else { return }
        data.transactions[idx].isReviewed = reviewed
        persistIfNeeded()
    }

    public func quickUpdateSplit(transactionId: UUID, mode: SplitMode) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == transactionId }) else { return }
        data.transactions[idx].split.mode = mode
        data.transactions[idx].isReviewed = true
        persistIfNeeded()
    }

    public func addReaction(transactionId: UUID, reaction: PartnerReaction) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == transactionId }) else { return }
        data.transactions[idx].reactions.append(reaction)
        persistIfNeeded()
    }

    private func applyBalanceDelta(for tx: Transaction, multiplier: Decimal) {
        guard let acctIdx = data.accounts.firstIndex(where: { $0.id == tx.accountId }) else { return }
        let isLiability = data.accounts[acctIdx].type.isLiability
        let amt = CurrencyFormatter.roundCents(tx.amount) * multiplier
        switch tx.kind {
        case .expense:
            // Expense increases credit card debt or reduces checking balance.
            data.accounts[acctIdx].balance += isLiability ? amt : -amt
        case .income:
            // Income reduces liability or increases asset balance.
            data.accounts[acctIdx].balance += isLiability ? -amt : amt
        case .transfer:
            break
        }
        data.accounts[acctIdx].balance = CurrencyFormatter.roundCents(data.accounts[acctIdx].balance)
    }

    // MARK: - Settlements

    public func recordSettlement(_ settlement: Settlement) {
        data.settlements.insert(settlement, at: 0)
        data.settlements.sort { $0.date > $1.date }
        persistIfNeeded()
    }

    public func deleteSettlement(id: UUID) {
        data.settlements.removeAll { $0.id == id }
        persistIfNeeded()
    }

    // MARK: - Budgets & Categories

    public func upsertBudget(_ item: BudgetItem) {
        if let idx = data.budgets.firstIndex(where: { $0.categoryId == item.categoryId }) {
            data.budgets[idx] = item
        } else {
            data.budgets.append(item)
        }
        persistIfNeeded()
    }

    public func addCategory(_ category: FinanceCategory) {
        data.categories.append(category)
        persistIfNeeded()
    }

    // MARK: - Recurring

    public func addRecurring(_ item: RecurringItem) {
        data.recurringItems.append(item)
        persistIfNeeded()
    }

    public func updateRecurring(_ item: RecurringItem) {
        guard let idx = data.recurringItems.firstIndex(where: { $0.id == item.id }) else { return }
        data.recurringItems[idx] = item
        persistIfNeeded()
    }

    public func deleteRecurring(id: UUID) {
        data.recurringItems.removeAll { $0.id == id }
        persistIfNeeded()
    }

    @discardableResult
    public func logRecurringPayment(id: UUID, paidDate: Date = Date()) -> Transaction? {
        guard let idx = data.recurringItems.firstIndex(where: { $0.id == id }) else { return nil }
        let (tx, updated) = RecurringEngine.logPayment(for: data.recurringItems[idx], paidDate: paidDate)
        data.recurringItems[idx] = updated
        addTransaction(tx, applyRules: false, adjustAccountBalance: true)
        return tx
    }

    // MARK: - Goals

    public func addGoal(_ goal: FinancialGoal) {
        data.goals.append(goal)
        persistIfNeeded()
    }

    public func updateGoal(_ goal: FinancialGoal) {
        guard let idx = data.goals.firstIndex(where: { $0.id == goal.id }) else { return }
        data.goals[idx] = goal
        persistIfNeeded()
    }

    public func contributeToGoal(goalId: UUID, partner: PartnerRole, amount: Decimal, note: String = "") {
        guard let idx = data.goals.firstIndex(where: { $0.id == goalId }) else { return }
        let rounded = CurrencyFormatter.roundCents(abs(amount))
        guard rounded > 0 else { return }
        data.goals[idx].currentAmount = CurrencyFormatter.roundCents(data.goals[idx].currentAmount + rounded)
        data.goals[idx].contributions.insert(
            GoalContribution(partner: partner, amount: rounded, note: note),
            at: 0
        )
        persistIfNeeded()
    }

    public func deleteGoal(id: UUID) {
        data.goals.removeAll { $0.id == id }
        persistIfNeeded()
    }

    // MARK: - Rules

    public func addRule(_ rule: TransactionRule, applyRetroactively: Bool = false) {
        data.rules.append(rule)
        if applyRetroactively {
            let result = RulesEngine.applyToExisting(rules: [rule], transactions: data.transactions)
            data.transactions = result.updated
        }
        persistIfNeeded()
    }

    public func updateRule(_ rule: TransactionRule) {
        guard let idx = data.rules.firstIndex(where: { $0.id == rule.id }) else { return }
        data.rules[idx] = rule
        persistIfNeeded()
    }

    public func deleteRule(id: UUID) {
        data.rules.removeAll { $0.id == id }
        persistIfNeeded()
    }

    // MARK: - CSV & Bank Sync Ingestion

    @discardableResult
    public func importCSVRows(
        _ rows: [CSVParsedRow],
        accountId: UUID,
        paidBy: PartnerRole,
        defaultSplitMode: SplitMode
    ) -> Int {
        var imported = 0
        for row in rows {
            let matchedCategory = matchCategory(named: row.rawCategory, kind: row.kind)
            let splitMode = row.kind == .expense ? (row.rawSplitMode ?? defaultSplitMode) : .personal
            let tx = Transaction(
                date: row.date,
                merchant: row.merchant,
                amount: row.amount,
                kind: row.kind,
                categoryId: matchedCategory.id,
                accountId: accountId,
                paidBy: paidBy,
                split: SplitConfiguration(mode: splitMode),
                isReviewed: false,
                notes: row.notes
            )
            addTransaction(tx, applyRules: true, adjustAccountBalance: false)
            imported += 1
        }
        return imported
    }

    public func ingestBankSyncResult(_ result: BankSyncResult) {
        for account in result.importedAccounts {
            if !data.accounts.contains(where: { $0.externalProviderId == account.externalProviderId && $0.externalProviderId != nil }) {
                data.accounts.append(account)
            }
        }
        for tx in result.importedTransactions {
            addTransaction(tx, applyRules: true, adjustAccountBalance: false)
        }
        persistIfNeeded()
    }

    private func matchCategory(named raw: String?, kind: TransactionKind) -> FinanceCategory {
        if kind == .income {
            return data.categories.first(where: { $0.id == DefaultCategories.paycheckId })
                ?? data.categories.first(where: { $0.isIncome })
                ?? DefaultCategories.all[12]
        }
        if kind == .transfer {
            return data.categories.first(where: { $0.id == DefaultCategories.transferId })
                ?? DefaultCategories.all[14]
        }
        if let raw, !raw.isEmpty {
            let lower = raw.lowercased()
            if let exact = data.categories.first(where: { $0.name.lowercased().contains(lower) || lower.contains($0.name.lowercased()) }) {
                return exact
            }
        }
        return data.categories.first(where: { $0.id == DefaultCategories.diningId }) ?? DefaultCategories.all[3]
    }
}
