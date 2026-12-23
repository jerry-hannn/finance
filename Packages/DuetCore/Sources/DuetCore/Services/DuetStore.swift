import Foundation

/// Summary returned when ingesting external transactions (Apple Pay, CSV, or bank feeds).
public struct IngestionBatchReport: Equatable, Sendable {
    public var addedCount: Int
    public var ignoredNoiseCount: Int
    public var deduplicatedCount: Int
    public var autoTransferCount: Int

    public init(addedCount: Int = 0, ignoredNoiseCount: Int = 0, deduplicatedCount: Int = 0, autoTransferCount: Int = 0) {
        self.addedCount = addedCount
        self.ignoredNoiseCount = ignoredNoiseCount
        self.deduplicatedCount = deduplicatedCount
        self.autoTransferCount = autoTransferCount
    }
}

/// Complete serializable state of a Duet couple household.
public struct DuetWorkspaceData: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var lastModifiedAt: Date
    public var deletedRecordIds: Set<UUID>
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
        schemaVersion: Int = 2,
        lastModifiedAt: Date = Date(),
        deletedRecordIds: Set<UUID> = [],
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
        self.lastModifiedAt = lastModifiedAt
        self.deletedRecordIds = deletedRecordIds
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

    /// Optional App Group container identifier for sharing data with Widgets & Shortcuts extensions.
    public static let appGroupIdentifier = "group.com.duetmoney.duet"

    public static func defaultDocumentsURL() -> URL {
        #if canImport(Darwin)
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            return groupURL.appendingPathComponent("duet_workspace_v2.json")
        }
        #endif
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("duet_workspace_v2.json")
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
/// Fidelity CMA & CC payment cleaning, two-phone merging, account reconciliation, and persistence.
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

    /// Reloads latest JSON from disk (e.g., after an Apple Pay AppIntent writes in the background).
    @discardableResult
    public func reloadFromDiskIfNewer() -> Bool {
        guard let repo = repository, let disk = try? repo.load() else { return false }
        if disk.lastModifiedAt > data.lastModifiedAt || disk.transactions.count != data.transactions.count {
            data = WorkspaceMerger.merge(local: data, remote: disk)
            return true
        }
        return false
    }

    /// Merges a remote household snapshot (e.g. from CloudKit) into local state and persists.
    public func mergeRemoteWorkspace(_ remote: DuetWorkspaceData) {
        data = WorkspaceMerger.merge(local: data, remote: remote)
        persistIfNeeded()
    }

    private func touchWorkspace() {
        data.lastModifiedAt = Date()
        persistIfNeeded()
    }

    // MARK: - Profile & Household

    public func updateProfile(_ profile: CoupleProfile) {
        data.profile = profile
        touchWorkspace()
    }

    public func resetToDemoData(referenceDate: Date = Date()) {
        data = DemoDataFactory.makeDemoWorkspace(referenceDate: referenceDate)
        touchWorkspace()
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
                    name: "\(cleanProfile.partnerA.name) Fidelity CMA",
                    institution: "Fidelity",
                    type: .checking,
                    ownership: .partnerA,
                    balance: 5000
                ),
                Account(
                    name: "\(cleanProfile.partnerB.name) Fidelity CMA",
                    institution: "Fidelity",
                    type: .checking,
                    ownership: .partnerB,
                    balance: 5000
                )
            ],
            categories: DefaultCategories.all,
            budgets: defaultBudgets
        )
        touchWorkspace()
    }

    // MARK: - Accounts & Investments

    public func addAccount(_ account: Account) {
        data.accounts.append(account)
        touchWorkspace()
    }

    public func updateAccount(_ account: Account) {
        guard let idx = data.accounts.firstIndex(where: { $0.id == account.id }) else { return }
        data.accounts[idx] = account
        touchWorkspace()
    }

    public func updateAccountBalance(accountId: UUID, newBalance: Decimal, at date: Date = Date()) {
        guard let idx = data.accounts.firstIndex(where: { $0.id == accountId }) else { return }
        data.accounts[idx].balance = newBalance
        data.accounts[idx].lastSyncedAt = date
        data.accounts[idx].balanceHistory.append(BalanceSnapshot(date: date, balance: newBalance))
        data.accounts[idx].balanceHistory.sort { $0.date < $1.date }
        touchWorkspace()
    }

    public func deleteAccount(id: UUID) {
        data.accounts.removeAll { $0.id == id }
        let removedHoldings = data.holdings.filter { $0.accountId == id }.map(\.id)
        data.holdings.removeAll { $0.accountId == id }
        data.deletedRecordIds.insert(id)
        for hid in removedHoldings { data.deletedRecordIds.insert(hid) }
        touchWorkspace()
    }

    public func addHolding(_ holding: InvestmentHolding) {
        data.holdings.append(holding)
        syncInvestmentAccountBalance(accountId: holding.accountId)
        touchWorkspace()
    }

    public func updateHolding(_ holding: InvestmentHolding) {
        guard let idx = data.holdings.firstIndex(where: { $0.id == holding.id }) else { return }
        data.holdings[idx] = holding
        syncInvestmentAccountBalance(accountId: holding.accountId)
        touchWorkspace()
    }

    public func deleteHolding(id: UUID) {
        let acctId = data.holdings.first(where: { $0.id == id })?.accountId
        data.holdings.removeAll { $0.id == id }
        data.deletedRecordIds.insert(id)
        if let acctId { syncInvestmentAccountBalance(accountId: acctId) }
        touchWorkspace()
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
        var finalTx = applyRules ? RulesEngine.apply(rules: data.rules, to: transaction) : transaction
        finalTx.updatedAt = Date()
        data.transactions.insert(finalTx, at: 0)
        data.transactions.sort { $0.date > $1.date }

        if adjustAccountBalance {
            applyBalanceDelta(for: finalTx, multiplier: 1)
        }
        touchWorkspace()
    }

    public func updateTransaction(_ transaction: Transaction) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == transaction.id }) else { return }
        let oldTx = data.transactions[idx]
        var updated = transaction
        updated.updatedAt = Date()
        applyBalanceDelta(for: oldTx, multiplier: -1)
        data.transactions[idx] = updated
        applyBalanceDelta(for: updated, multiplier: 1)
        data.transactions.sort { $0.date > $1.date }
        touchWorkspace()
    }

    public func deleteTransaction(id: UUID) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == id }) else { return }
        let removed = data.transactions.remove(at: idx)
        data.deletedRecordIds.insert(id)
        applyBalanceDelta(for: removed, multiplier: -1)
        touchWorkspace()
    }

    public func markTransactionReviewed(id: UUID, reviewed: Bool = true) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == id }) else { return }
        data.transactions[idx].isReviewed = reviewed
        data.transactions[idx].updatedAt = Date()
        touchWorkspace()
    }

    public func quickUpdateSplit(transactionId: UUID, mode: SplitMode) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == transactionId }) else { return }
        data.transactions[idx].split.mode = mode
        data.transactions[idx].isReviewed = true
        data.transactions[idx].updatedAt = Date()
        touchWorkspace()
    }

    public func addReaction(transactionId: UUID, reaction: PartnerReaction) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == transactionId }) else { return }
        data.transactions[idx].reactions.append(reaction)
        data.transactions[idx].updatedAt = Date()
        touchWorkspace()
    }

    private func applyBalanceDelta(for tx: Transaction, multiplier: Decimal) {
        guard let acctIdx = data.accounts.firstIndex(where: { $0.id == tx.accountId }) else { return }
        let isLiability = data.accounts[acctIdx].type.isLiability
        let amt = CurrencyFormatter.roundCents(tx.amount) * multiplier
        switch tx.kind {
        case .expense:
            data.accounts[acctIdx].balance += isLiability ? amt : -amt
        case .income:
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
        touchWorkspace()
    }

    public func deleteSettlement(id: UUID) {
        data.settlements.removeAll { $0.id == id }
        data.deletedRecordIds.insert(id)
        touchWorkspace()
    }

    // MARK: - Budgets & Categories

    public func upsertBudget(_ item: BudgetItem) {
        if let idx = data.budgets.firstIndex(where: { $0.categoryId == item.categoryId }) {
            data.budgets[idx] = item
        } else {
            data.budgets.append(item)
        }
        touchWorkspace()
    }

    public func addCategory(_ category: FinanceCategory) {
        data.categories.append(category)
        touchWorkspace()
    }

    // MARK: - Recurring

    public func addRecurring(_ item: RecurringItem) {
        data.recurringItems.append(item)
        touchWorkspace()
    }

    public func updateRecurring(_ item: RecurringItem) {
        guard let idx = data.recurringItems.firstIndex(where: { $0.id == item.id }) else { return }
        data.recurringItems[idx] = item
        touchWorkspace()
    }

    public func deleteRecurring(id: UUID) {
        data.recurringItems.removeAll { $0.id == id }
        data.deletedRecordIds.insert(id)
        touchWorkspace()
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
        touchWorkspace()
    }

    public func updateGoal(_ goal: FinancialGoal) {
        guard let idx = data.goals.firstIndex(where: { $0.id == goal.id }) else { return }
        data.goals[idx] = goal
        touchWorkspace()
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
        touchWorkspace()
    }

    public func deleteGoal(id: UUID) {
        data.goals.removeAll { $0.id == id }
        data.deletedRecordIds.insert(id)
        touchWorkspace()
    }

    // MARK: - Rules

    public func addRule(_ rule: TransactionRule, applyRetroactively: Bool = false) {
        data.rules.append(rule)
        if applyRetroactively {
            let result = RulesEngine.applyToExisting(rules: [rule], transactions: data.transactions)
            data.transactions = result.updated
        }
        touchWorkspace()
    }

    public func updateRule(_ rule: TransactionRule) {
        guard let idx = data.rules.firstIndex(where: { $0.id == rule.id }) else { return }
        data.rules[idx] = rule
        touchWorkspace()
    }

    public func deleteRule(id: UUID) {
        data.rules.removeAll { $0.id == id }
        data.deletedRecordIds.insert(id)
        touchWorkspace()
    }

    // MARK: - Apple Pay, CSV & Bank Sync Ingestion (with Fidelity CMA & CC Payment Cleaning)

    /// Captures a single Apple Pay tap (or external charge) straight into the Swipe-to-Sort inbox.
    @discardableResult
    public func ingestApplePayTap(
        amount: Decimal,
        merchant: String,
        cardName: String? = nil,
        date: Date = Date(),
        paidBy: PartnerRole? = nil
    ) -> IngestionDecision {
        let partner = paidBy ?? data.profile.activeUserRole
        let matchedAccount = TransactionIngestionEngine.matchAccount(
            cardHint: cardName,
            paidBy: partner,
            accounts: data.accounts
        )
        let accountId = matchedAccount?.id ?? data.accounts.first?.id ?? UUID()
        let note = cardName.map { "Apple Pay (\($0))" } ?? "Apple Pay"

        let decision = TransactionIngestionEngine.evaluateIncoming(
            date: date,
            merchant: merchant,
            amount: amount,
            kind: .expense,
            accountId: accountId,
            paidBy: partner,
            explicitSplit: .personal,
            notes: note,
            existingTransactions: data.transactions,
            categories: data.categories,
            rules: data.rules
        )

        if case .accepted(let cleanTx) = decision {
            // Keep Apple Pay taps unsorted (isReviewed = false) for the Tinder swipe deck unless auto-transfer!
            var inboxTx = cleanTx
            if inboxTx.kind == .expense {
                inboxTx.isReviewed = false
            }
            addTransaction(inboxTx, applyRules: false, adjustAccountBalance: true)
            return .accepted(inboxTx)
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
        var report = IngestionBatchReport()
        for row in rows {
            let explicitCategory = row.rawCategory.flatMap { matchCategory(named: $0, kind: row.kind)?.id }
            let splitConfig = SplitConfiguration(mode: row.kind == .expense ? (row.rawSplitMode ?? defaultSplitMode) : .personal)

            let decision = TransactionIngestionEngine.evaluateIncoming(
                date: row.date,
                merchant: row.merchant,
                amount: row.amount,
                kind: row.kind,
                accountId: accountId,
                paidBy: paidBy,
                explicitCategoryId: explicitCategory,
                explicitSplit: splitConfig,
                notes: row.notes,
                existingTransactions: data.transactions,
                categories: data.categories,
                rules: data.rules
            )

            switch decision {
            case .ignoredNoise:
                report.ignoredNoiseCount += 1
            case .mergedDuplicate:
                report.deduplicatedCount += 1
            case .accepted(let tx):
                if tx.kind == .transfer && row.kind != .transfer {
                    report.autoTransferCount += 1
                }
                addTransaction(tx, applyRules: false, adjustAccountBalance: false)
                report.addedCount += 1
            }
        }
        return report
    }

    @discardableResult
    public func ingestBankSyncResult(_ result: BankSyncResult) -> IngestionBatchReport {
        for account in result.importedAccounts {
            if !data.accounts.contains(where: { $0.externalProviderId == account.externalProviderId && $0.externalProviderId != nil }) {
                data.accounts.append(account)
            }
        }
        var report = IngestionBatchReport()
        for tx in result.importedTransactions {
            let decision = TransactionIngestionEngine.evaluateIncoming(
                date: tx.date,
                merchant: tx.merchant,
                amount: tx.amount,
                kind: tx.kind,
                accountId: tx.accountId,
                paidBy: tx.paidBy,
                explicitCategoryId: tx.categoryId,
                explicitSplit: tx.split,
                notes: tx.notes,
                existingTransactions: data.transactions,
                categories: data.categories,
                rules: data.rules
            )
            switch decision {
            case .ignoredNoise:
                report.ignoredNoiseCount += 1
            case .mergedDuplicate:
                report.deduplicatedCount += 1
            case .accepted(let cleanTx):
                if cleanTx.kind == .transfer && tx.kind != .transfer {
                    report.autoTransferCount += 1
                }
                addTransaction(cleanTx, applyRules: false, adjustAccountBalance: false)
                report.addedCount += 1
            }
        }
        touchWorkspace()
        return report
    }

    private func matchCategory(named raw: String?, kind: TransactionKind) -> FinanceCategory? {
        if kind == .income {
            return data.categories.first(where: { $0.id == DefaultCategories.paycheckId })
                ?? data.categories.first(where: { $0.isIncome })
        }
        if kind == .transfer {
            return data.categories.first(where: { $0.id == DefaultCategories.transferId })
        }
        if let raw, !raw.isEmpty {
            let lower = raw.lowercased()
            if let exact = data.categories.first(where: { $0.name.lowercased().contains(lower) || lower.contains($0.name.lowercased()) }) {
                return exact
            }
        }
        return nil
    }
}
