import Foundation

/// Summary returned when ingesting external transactions (Apple Pay, CSV, or bank feeds).
public struct IngestionBatchReport: Equatable, Sendable {
    public var addedCount: Int
    public var updatedPendingCount: Int
    public var removedCount: Int
    public var ignoredNoiseCount: Int
    public var deduplicatedCount: Int
    public var autoTransferCount: Int
    public var holdingsSyncedCount: Int
    public var potentialSettlementHints: [PotentialSettlementHint]

    public init(
        addedCount: Int = 0,
        updatedPendingCount: Int = 0,
        removedCount: Int = 0,
        ignoredNoiseCount: Int = 0,
        deduplicatedCount: Int = 0,
        autoTransferCount: Int = 0,
        holdingsSyncedCount: Int = 0,
        potentialSettlementHints: [PotentialSettlementHint] = []
    ) {
        self.addedCount = addedCount
        self.updatedPendingCount = updatedPendingCount
        self.removedCount = removedCount
        self.ignoredNoiseCount = ignoredNoiseCount
        self.deduplicatedCount = deduplicatedCount
        self.autoTransferCount = autoTransferCount
        self.holdingsSyncedCount = holdingsSyncedCount
        self.potentialSettlementHints = potentialSettlementHints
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
        schemaVersion: Int = 4,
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
    public private(set) var didMigrateOnLoad: Bool = false
    private let repository: DuetRepository?

    public init(data: DuetWorkspaceData, repository: DuetRepository? = nil) {
        self.data = data
        self.repository = repository
        if migrateWorkspaceIfNeeded() {
            didMigrateOnLoad = true
            persistIfNeeded()
        }
    }

    public func consumeDidMigrateOnLoad() -> Bool {
        let flag = didMigrateOnLoad
        didMigrateOnLoad = false
        return flag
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

    /// Loads saved household state if present, or initializes a clean pre-onboarding workspace so
    /// brand-new installs open the guided Setup Flow instead of dumping users into sample data.
    public static func loadOrPrepareOnboarding(repository: DuetRepository? = nil) -> DuetStore {
        if let repo = repository, let loaded = try? repo.load() {
            return DuetStore(data: loaded, repository: repo)
        }
        let freshProfile = CoupleProfile(hasCompletedOnboarding: false)
        let fresh = DuetWorkspaceData(
            profile: freshProfile,
            accounts: [],
            categories: DefaultCategories.all
        )
        return DuetStore(data: fresh, repository: repository)
    }

    /// Backfills newly introduced built-in categories (Investments, Credit Card Payment, Other)
    /// into existing saved workspaces without disturbing custom user categories.
    @discardableResult
    private func ensureSystemCategories() -> Bool {
        var changed = false
        let existingIds = Set(data.categories.map(\.id))
        for systemCat in DefaultCategories.all {
            if !existingIds.contains(systemCat.id) && !data.deletedRecordIds.contains(systemCat.id) {
                data.categories.append(systemCat)
                changed = true
            }
        }
        return changed
    }

    /// One-time schema upgrades:
    /// - v2 -> v3: backfills system categories and reclassifies legacy unsplit CC payments & brokerage transfers.
    /// - v3 -> v4: collapses any duplicate bank-synced accounts/transactions/holdings created across paired phones.
    @discardableResult
    private func migrateWorkspaceIfNeeded(now: Date = Date()) -> Bool {
        var changed = ensureSystemCategories()
        if data.schemaVersion < 3 {
            let reclassified = reclassifyAutoCategorizedTransactions(now: now)
            data.schemaVersion = 3
            if reclassified > 0 {
                data.lastModifiedAt = now
            }
            changed = true
        }
        if data.schemaVersion < 4 {
            let dedup = WorkspaceMerger.deduplicateSyncedRecords(in: data)
            data = dedup.workspace
            data.schemaVersion = 4
            if dedup.removedCount > 0 {
                data.lastModifiedAt = now
            }
            changed = true
        }
        return changed
    }

    /// Re-evaluates unsplit credit card bill payments and brokerage transfers so legacy synced rows
    /// move cleanly into Credit Card Payment or Investments (`.transfer`, excluded from monthly spending).
    @discardableResult
    public func reclassifyAutoCategorizedTransactions(now: Date = Date()) -> Int {
        ensureSystemCategories()
        let accountTypeById = Dictionary(uniqueKeysWithValues: data.accounts.map { ($0.id, $0.type) })
        var updatedCount = 0

        for idx in data.transactions.indices {
            var tx = data.transactions[idx]
            // Never override expenses the couple explicitly split together (50/50, Fair, Treat, etc.).
            if tx.kind == .expense && tx.split.mode != .personal { continue }

            let acctType = accountTypeById[tx.accountId]
            if TransactionIngestionEngine.isCreditCardPayment(
                merchant: tx.merchant,
                notes: tx.notes,
                accountType: acctType,
                rawKind: tx.kind
            ) {
                if tx.kind != .transfer || tx.categoryId != DefaultCategories.creditCardPaymentId || !tx.isReviewed {
                    tx.kind = .transfer
                    tx.categoryId = DefaultCategories.creditCardPaymentId
                    tx.isReviewed = true
                    tx.updatedAt = now
                    data.transactions[idx] = tx
                    updatedCount += 1
                }
            } else if TransactionIngestionEngine.isInvestmentTransfer(
                merchant: tx.merchant,
                notes: tx.notes,
                accountType: acctType
            ) {
                if tx.kind != .transfer || tx.categoryId != DefaultCategories.investmentsId || !tx.isReviewed {
                    tx.kind = .transfer
                    tx.categoryId = DefaultCategories.investmentsId
                    tx.isReviewed = true
                    tx.updatedAt = now
                    data.transactions[idx] = tx
                    updatedCount += 1
                }
            }
        }

        return updatedCount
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
            ensureSystemCategories()
            return true
        }
        return false
    }

    /// Merges a remote household snapshot into local state and persists.
    public func mergeRemoteWorkspace(_ remote: DuetWorkspaceData) {
        data = WorkspaceMerger.merge(local: data, remote: remote)
        migrateWorkspaceIfNeeded()
        persistIfNeeded()
    }

    /// Replaces local state with a joined remote household (e.g. when Phone 2 pairs via invite code),
    /// preserving only this device's local `activeUserRole` so pre-join sample data is never duplicated.
    public func replaceWithRemoteWorkspace(_ remote: DuetWorkspaceData) {
        let localRole = data.profile.activeUserRole
        var adopted = remote
        adopted.profile.activeUserRole = localRole
        data = adopted
        migrateWorkspaceIfNeeded()
        persistIfNeeded()
    }

    private func collectAllRecordIds(from workspace: DuetWorkspaceData) -> Set<UUID> {
        var ids = workspace.deletedRecordIds
        ids.formUnion(workspace.accounts.map(\.id))
        ids.formUnion(workspace.holdings.map(\.id))
        ids.formUnion(workspace.transactions.map(\.id))
        ids.formUnion(workspace.settlements.map(\.id))
        ids.formUnion(workspace.budgets.map(\.id))
        ids.formUnion(workspace.recurringItems.map(\.id))
        ids.formUnion(workspace.goals.map(\.id))
        ids.formUnion(workspace.rules.map(\.id))
        return ids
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
        let tombstones = collectAllRecordIds(from: data)
        var freshDemo = DemoDataFactory.makeDemoWorkspace(referenceDate: referenceDate)
        freshDemo.deletedRecordIds.formUnion(tombstones)
        data = freshDemo
        touchWorkspace()
    }

    public func startFreshBlankHousehold(
        profile: CoupleProfile,
        budgets: [BudgetItem] = [],
        seedStarterAccounts: Bool = false
    ) {
        let tombstones = collectAllRecordIds(from: data)
        var cleanProfile = profile
        cleanProfile.hasCompletedOnboarding = true
        let activeBudgets = budgets.filter { $0.monthlyLimit > 0 }
        let initialAccounts: [Account] = seedStarterAccounts ? [
            Account(
                name: "\(cleanProfile.partnerA.name) Fidelity CMA",
                institution: "Fidelity",
                type: .checking,
                ownership: .partnerA,
                balance: 0
            ),
            Account(
                name: "\(cleanProfile.partnerB.name) Fidelity CMA",
                institution: "Fidelity",
                type: .checking,
                ownership: .partnerB,
                balance: 0
            )
        ] : []
        data = DuetWorkspaceData(
            deletedRecordIds: tombstones,
            profile: cleanProfile,
            accounts: initialAccounts,
            categories: DefaultCategories.all,
            budgets: activeBudgets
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

    /// Assigns 100% of an expense to `ownerRole` (handling AU cards cleanly):
    /// cardholder's own solo -> `.personal`; other partner on AU card -> `.paidForPartner` (100% IOU).
    public func assignExpenseOwner(transactionId: UUID, ownerRole: PartnerRole) {
        guard let idx = data.transactions.firstIndex(where: { $0.id == transactionId }) else { return }
        let paidBy = data.transactions[idx].paidBy
        data.transactions[idx].split = SplitConfiguration(
            mode: SplitEngine.soloSplitMode(forOwner: ownerRole, paidBy: paidBy)
        )
        data.transactions[idx].isReviewed = true
        data.transactions[idx].updatedAt = Date()
        touchWorkspace()
    }

    /// Moves reviewed spending expenses (never transfers, card payments, investments, income,
    /// transactions before the household's tracking start date, or the other partner's private solo expenses)
    /// back into the Swipe-to-Sort queue.
    @discardableResult
    public func requeueReviewedExpenses(
        in month: MonthKey? = nil,
        calendar: Calendar = .current
    ) -> Int {
        let excludedIds = Set(data.categories.filter(\.isExcludedFromBudget).map(\.id))
        let now = Date()
        var count = 0

        for idx in data.transactions.indices {
            let tx = data.transactions[idx]
            guard tx.kind == .expense,
                  tx.isReviewed,
                  !data.profile.isBeforeTrackingStart(tx.date, calendar: calendar),
                  !excludedIds.contains(tx.categoryId),
                  !data.profile.isTransactionMaskedForActiveViewer(tx) else {
                continue
            }
            if let month, !DateHelpers.isSameMonth(tx.date, month: month, calendar: calendar) {
                continue
            }
            data.transactions[idx].isReviewed = false
            data.transactions[idx].split = .personal
            data.transactions[idx].updatedAt = now
            count += 1
        }

        if count > 0 {
            touchWorkspace()
        }
        return count
    }

    /// Counts how many stored transactions fall strictly before the calendar day of `date`.
    public func countTransactionsBefore(_ date: Date, calendar: Calendar = .current) -> Int {
        let cutoffDay = DateHelpers.isoDayString(for: date, calendar: calendar)
        return data.transactions.filter {
            DateHelpers.isoDayString(for: $0.date, calendar: calendar) < cutoffDay
        }.count
    }

    /// Sets the household's inclusive tracking start date (synced across both phones) and optionally
    /// drops all existing transactions strictly before that calendar day without altering account balances.
    /// Future Plaid & bank syncs automatically skip transactions older than this date.
    @discardableResult
    public func setTrackingStartDate(
        _ date: Date?,
        pruneOlderTransactions: Bool = true,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        data.profile.setTrackingStartDate(date, updatedAt: now, calendar: calendar)
        var droppedCount = 0

        if pruneOlderTransactions, date != nil {
            let toDrop = data.transactions.filter {
                data.profile.isBeforeTrackingStart($0.date, calendar: calendar)
            }
            if !toDrop.isEmpty {
                let dropIds = Set(toDrop.map(\.id))
                data.transactions.removeAll { dropIds.contains($0.id) }
                data.deletedRecordIds.formUnion(dropIds)
                droppedCount = toDrop.count
            }
        }

        touchWorkspace()
        return droppedCount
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

    public func deleteBudget(categoryId: UUID) {
        let removedIds = data.budgets.filter { $0.categoryId == categoryId }.map(\.id)
        guard !removedIds.isEmpty else { return }
        data.budgets.removeAll { $0.categoryId == categoryId }
        data.deletedRecordIds.formUnion(removedIds)
        touchWorkspace()
    }

    public func replaceBudgets(_ newBudgets: [BudgetItem]) {
        let existingByCategory = Dictionary(uniqueKeysWithValues: data.budgets.map { ($0.categoryId, $0) })
        var preserved: [BudgetItem] = []
        var keptCategoryIds = Set<UUID>()

        for incoming in newBudgets where incoming.monthlyLimit > 0 {
            guard !keptCategoryIds.contains(incoming.categoryId) else { continue }
            keptCategoryIds.insert(incoming.categoryId)
            if let existing = existingByCategory[incoming.categoryId] {
                preserved.append(
                    BudgetItem(
                        id: existing.id,
                        categoryId: incoming.categoryId,
                        monthlyLimit: incoming.monthlyLimit,
                        rolloverEnabled: incoming.rolloverEnabled,
                        startingRollover: existing.startingRollover
                    )
                )
            } else {
                preserved.append(incoming)
            }
        }

        let removedIds = data.budgets
            .filter { !keptCategoryIds.contains($0.categoryId) }
            .map(\.id)
        data.deletedRecordIds.formUnion(removedIds)
        data.budgets = preserved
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
            accountType: matchedAccount?.type,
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
        ensureSystemCategories()
        let accountType = data.accounts.first(where: { $0.id == accountId })?.type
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
                accountType: accountType,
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
        ensureSystemCategories()
        for account in result.importedAccounts {
            if !data.accounts.contains(where: { $0.externalProviderId == account.externalProviderId && $0.externalProviderId != nil }) {
                data.accounts.append(account)
            }
        }
        let accountTypeById = Dictionary(uniqueKeysWithValues: data.accounts.map { ($0.id, $0.type) })
        var report = IngestionBatchReport()
        for tx in result.importedTransactions {
            if data.profile.isBeforeTrackingStart(tx.date) {
                report.ignoredNoiseCount += 1
                continue
            }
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
                accountType: accountTypeById[tx.accountId],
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

    /// Reconciles a live Plaid feed from the Cloudflare Worker into DuetStore:
    /// - Upserts account balances & credit limits by Plaid `account_id`
    /// - Upgrades pending transactions -> posted in place while preserving 50/50 / Solo swipe decisions
    /// - Removes canceled pending authorizations
    /// - Filters Fidelity CMA SPAXX sweeps & auto-classifies CC autopays & investment transfers as `.transfer`
    /// - Surfaces hints when a Venmo/Zelle/Apple Cash transfer looks like a partner settlement
    @discardableResult
    public func ingestPlaidFeed(_ feed: PlaidFeedPayload, now: Date = Date()) -> IngestionBatchReport {
        ensureSystemCategories()
        var report = IngestionBatchReport()
        var plaidAccountMap: [String: UUID] = [:]

        // 1. Upsert Plaid accounts
        for plaidAcct in feed.accounts {
            let roundedBalance = CurrencyFormatter.roundCents(Decimal(plaidAcct.currentBalance))
            let roundedLimit = plaidAcct.creditLimit.map { CurrencyFormatter.roundCents(Decimal($0)) }

            if let idx = data.accounts.firstIndex(where: { $0.externalProviderId == plaidAcct.accountId }) {
                let prevBalance = data.accounts[idx].balance
                data.accounts[idx].name = plaidAcct.name
                data.accounts[idx].institution = plaidAcct.institutionName
                data.accounts[idx].type = plaidAcct.mappedAccountType
                data.accounts[idx].mask = plaidAcct.mask ?? data.accounts[idx].mask
                data.accounts[idx].balance = roundedBalance
                data.accounts[idx].creditLimit = roundedLimit ?? data.accounts[idx].creditLimit
                data.accounts[idx].plaidItemId = plaidAcct.itemId
                data.accounts[idx].isManual = false
                data.accounts[idx].lastSyncedAt = now
                if prevBalance != roundedBalance {
                    data.accounts[idx].balanceHistory.append(BalanceSnapshot(date: now, balance: roundedBalance))
                    data.accounts[idx].balanceHistory.sort { $0.date < $1.date }
                }
                plaidAccountMap[plaidAcct.accountId] = data.accounts[idx].id
            } else {
                let newAccount = Account(
                    name: plaidAcct.name,
                    institution: plaidAcct.institutionName,
                    type: plaidAcct.mappedAccountType,
                    ownership: plaidAcct.mappedOwnership,
                    balance: roundedBalance,
                    creditLimit: roundedLimit,
                    mask: plaidAcct.mask,
                    isManual: false,
                    externalProviderId: plaidAcct.accountId,
                    plaidItemId: plaidAcct.itemId,
                    lastSyncedAt: now
                )
                data.accounts.append(newAccount)
                plaidAccountMap[plaidAcct.accountId] = newAccount.id
            }
        }

        // Index existing Plaid accounts even if feed.accounts was partial
        for acct in data.accounts {
            if let ext = acct.externalProviderId, plaidAccountMap[ext] == nil {
                plaidAccountMap[ext] = acct.id
            }
        }
        let accountTypeById = Dictionary(uniqueKeysWithValues: data.accounts.map { ($0.id, $0.type) })

        // 2. Reconcile active/posted Plaid transactions (process posted first so pending->posted upgrades win before removals!)
        let sortedIncoming = feed.transactions.sorted { lhs, rhs in
            if lhs.pending != rhs.pending { return !lhs.pending }
            return lhs.date > rhs.date
        }

        let isoDateParser = DateFormatter()
        isoDateParser.locale = Locale(identifier: "en_US_POSIX")
        isoDateParser.dateFormat = "yyyy-MM-dd"

        var upgradedPendingIds: Set<String> = []

        for incoming in sortedIncoming {
            if data.profile.isISODayBeforeTrackingStart(incoming.date) {
                report.ignoredNoiseCount += 1
                continue
            }
            let txDate = isoDateParser.date(from: incoming.date) ?? now
            let displayMerchant = (incoming.merchantName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? incoming.merchantName!.trimmingCharacters(in: .whitespacesAndNewlines)
                : incoming.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let roundedAmount = CurrencyFormatter.roundCents(Decimal(abs(incoming.amount)))
            guard roundedAmount > 0, !displayMerchant.isEmpty else { continue }

            // Plaid convention: positive = outflow (expense), negative = inflow (income/refund)
            let rawKind: TransactionKind = incoming.amount < 0 ? .income : .expense
            let localAccountId = plaidAccountMap[incoming.accountId] ?? data.accounts.first?.id ?? UUID()
            let localAccountType = accountTypeById[localAccountId]
            let rawNotes = incoming.name != displayMerchant ? incoming.name : ""

            // Case A: Exact Plaid transaction_id already stored -> update metadata in place, preserve user's split/review,
            // and self-heal unsplit legacy rows when Plaid PFC identifies a CC payment, investment transfer, or non-food fallback!
            if let existingIdx = data.transactions.firstIndex(where: { $0.externalId == incoming.transactionId }) {
                var existing = data.transactions[existingIdx]
                var didChange = false
                if existing.amount != roundedAmount || existing.isPending != incoming.pending || existing.merchant != displayMerchant {
                    existing.amount = roundedAmount
                    existing.date = txDate
                    existing.merchant = displayMerchant
                    existing.isPending = incoming.pending
                    didChange = true
                }

                let isUnsplit = (existing.kind != .expense || existing.split.mode == .personal)
                if isUnsplit {
                    if TransactionIngestionEngine.isCreditCardPayment(
                        merchant: displayMerchant,
                        notes: rawNotes.isEmpty ? existing.notes : rawNotes,
                        plaidPrimary: incoming.categoryPrimary,
                        plaidDetailed: incoming.categoryDetailed,
                        accountType: localAccountType,
                        rawKind: rawKind
                    ) {
                        if existing.kind != .transfer || existing.categoryId != DefaultCategories.creditCardPaymentId {
                            existing.kind = .transfer
                            existing.categoryId = DefaultCategories.creditCardPaymentId
                            existing.isReviewed = true
                            didChange = true
                        }
                    } else if TransactionIngestionEngine.isInvestmentTransfer(
                        merchant: displayMerchant,
                        notes: rawNotes.isEmpty ? existing.notes : rawNotes,
                        plaidPrimary: incoming.categoryPrimary,
                        plaidDetailed: incoming.categoryDetailed,
                        accountType: localAccountType
                    ) {
                        if existing.kind != .transfer || existing.categoryId != DefaultCategories.investmentsId {
                            existing.kind = .transfer
                            existing.categoryId = DefaultCategories.investmentsId
                            existing.isReviewed = true
                            didChange = true
                        }
                    } else if !existing.isReviewed
                        && existing.kind == .expense
                        && ((existing.categoryId == DefaultCategories.diningId && incoming.categoryPrimary?.uppercased() != "FOOD_AND_DRINK")
                            || (existing.categoryId == DefaultCategories.dateNightId && incoming.categoryPrimary?.uppercased() == "ENTERTAINMENT")) {
                        let remapped = TransactionIngestionEngine.mapPlaidCategory(
                            primary: incoming.categoryPrimary,
                            detailed: incoming.categoryDetailed,
                            merchant: displayMerchant,
                            kind: rawKind,
                            categories: data.categories,
                            notes: rawNotes,
                            accountType: localAccountType
                        )
                        if remapped != existing.categoryId {
                            existing.categoryId = remapped
                            didChange = true
                        }
                    }
                }

                if didChange {
                    existing.updatedAt = now
                    data.transactions[existingIdx] = existing
                    report.updatedPendingCount += 1
                }
                continue
            }

            // Case B: Posted charge replacing an existing Pending Plaid charge -> upgrade in place & KEEP swipe split!
            if let pendingId = incoming.pendingTransactionId,
               let pendingIdx = data.transactions.firstIndex(where: { $0.externalId == pendingId }) {
                var existing = data.transactions[pendingIdx]
                existing.externalId = incoming.transactionId
                existing.pendingExternalId = pendingId
                existing.isPending = incoming.pending
                existing.amount = roundedAmount
                existing.date = txDate
                existing.merchant = displayMerchant
                existing.updatedAt = now
                data.transactions[pendingIdx] = existing
                upgradedPendingIds.insert(pendingId)
                report.updatedPendingCount += 1
                continue
            }

            // Case C: Brand-new Plaid transaction -> clean Fidelity sweeps, classify CC autopays & investments,
            // dedup against manual/Apple Pay entries or an unlinked pending Plaid hold on the same account
            // (never merge two distinct posted Plaid transaction_ids).
            let mappedCategory = TransactionIngestionEngine.mapPlaidCategory(
                primary: incoming.categoryPrimary,
                detailed: incoming.categoryDetailed,
                merchant: displayMerchant,
                kind: rawKind,
                categories: data.categories,
                notes: rawNotes,
                accountType: localAccountType
            )

            let fuzzyCandidates = data.transactions.filter { candidate in
                if candidate.externalId == nil {
                    return true
                }
                if candidate.isPending && !incoming.pending && candidate.accountId == localAccountId {
                    return true
                }
                return false
            }

            let decision = TransactionIngestionEngine.evaluateIncoming(
                date: txDate,
                merchant: displayMerchant,
                amount: roundedAmount,
                kind: rawKind,
                accountId: localAccountId,
                paidBy: incoming.partnerRole,
                explicitCategoryId: mappedCategory,
                explicitSplit: .personal,
                notes: rawNotes,
                plaidPrimary: incoming.categoryPrimary,
                plaidDetailed: incoming.categoryDetailed,
                accountType: localAccountType,
                existingTransactions: fuzzyCandidates,
                categories: data.categories,
                rules: data.rules
            )

            switch decision {
            case .ignoredNoise:
                report.ignoredNoiseCount += 1
            case .mergedDuplicate(let existingId):
                if let idx = data.transactions.firstIndex(where: { $0.id == existingId }) {
                    if data.transactions[idx].externalId == nil {
                        // Attach externalId to existing manual/Apple Pay entry so future Plaid updates link cleanly.
                        data.transactions[idx].externalId = incoming.transactionId
                        data.transactions[idx].pendingExternalId = incoming.pendingTransactionId
                        data.transactions[idx].isPending = incoming.pending
                        data.transactions[idx].updatedAt = now
                    } else if data.transactions[idx].isPending && !incoming.pending {
                        // Upgrade an unlinked pending Plaid hold -> posted in place while preserving swipe decision!
                        let oldPendingExt = data.transactions[idx].externalId
                        if let oldPendingExt {
                            upgradedPendingIds.insert(oldPendingExt)
                        }
                        data.transactions[idx].externalId = incoming.transactionId
                        data.transactions[idx].pendingExternalId = incoming.pendingTransactionId ?? oldPendingExt
                        data.transactions[idx].isPending = false
                        data.transactions[idx].amount = roundedAmount
                        data.transactions[idx].date = txDate
                        data.transactions[idx].merchant = displayMerchant
                        data.transactions[idx].updatedAt = now
                        report.updatedPendingCount += 1
                    }
                }
                report.deduplicatedCount += 1
            case .accepted(var cleanTx):
                cleanTx.externalId = incoming.transactionId
                cleanTx.pendingExternalId = incoming.pendingTransactionId
                cleanTx.isPending = incoming.pending
                if cleanTx.kind == .transfer && rawKind != .transfer {
                    report.autoTransferCount += 1
                }
                // Check for potential partner settlement (e.g. Venmo/Zelle to partner)
                if let hint = TransactionIngestionEngine.detectPotentialPartnerSettlement(
                    transactionId: cleanTx.id,
                    merchant: cleanTx.merchant,
                    notes: cleanTx.notes,
                    amount: cleanTx.amount,
                    date: cleanTx.date,
                    paidBy: cleanTx.paidBy,
                    profile: data.profile
                ) {
                    report.potentialSettlementHints.append(hint)
                }
                // Balance comes authoritatively from Plaid account snapshot, so do not double-adjust account balance.
                addTransaction(cleanTx, applyRules: false, adjustAccountBalance: false)
                report.addedCount += 1
            }
        }

        // 3. Remove canceled pending transactions that were NOT upgraded to posted
        let removedSet = Set(feed.removedTransactionIds).subtracting(upgradedPendingIds)
        if !removedSet.isEmpty {
            let toRemove = data.transactions.filter { tx in
                guard let ext = tx.externalId else { return false }
                return removedSet.contains(ext)
            }
            for tx in toRemove {
                data.transactions.removeAll { $0.id == tx.id }
                data.deletedRecordIds.insert(tx.id)
                report.removedCount += 1
            }
        }

        // 4. Reconcile Plaid investment holdings (Roth IRA, 401k, brokerage — skip pure cash sweep inside Checking/CMA)
        if !feed.holdings.isEmpty {
            let localAccountById = Dictionary(uniqueKeysWithValues: data.accounts.map { ($0.id, $0) })
            var activeHoldingKeysByLocalAccount: [UUID: Set<String>] = [:]

            for incoming in feed.holdings {
                guard let localAccountId = plaidAccountMap[incoming.accountId],
                      let localAccount = localAccountById[localAccountId] else {
                    continue
                }

                let mappedClass = incoming.mappedAssetClass
                // Don't double-count core cash/money-market sweep (e.g. SPAXX) inside Checking/CMA accounts as portfolio investments.
                if (localAccount.type == .checking || localAccount.type == .savings) && mappedClass == .cash {
                    continue
                }

                let rawQty = Decimal(incoming.quantity)
                let rawVal = Decimal(incoming.institutionValue)
                let shares: Decimal
                let currentPrice: Decimal
                if rawQty > 0 {
                    shares = rawQty
                    if incoming.institutionPrice > 0 {
                        currentPrice = Decimal(incoming.institutionPrice)
                    } else if rawVal > 0 {
                        currentPrice = rawVal / rawQty
                    } else {
                        currentPrice = 1
                    }
                } else if rawVal > 0 {
                    shares = rawVal
                    currentPrice = 1
                } else {
                    continue
                }

                // Plaid's costBasis is TOTAL cost basis across all shares; convert to per-share averageCostBasis.
                // Workplace 401(k) plans (e.g. VIIIX, JLGMX) often omit cost_basis (nil) — mark hasCostBasis = false
                // unless the user manually entered a cost basis on that position.
                let incomingHasCostBasis = (incoming.costBasis ?? 0) > 0 && shares > 0
                let incomingAvgCostBasis: Decimal = incomingHasCostBasis
                    ? Decimal(incoming.costBasis!) / shares
                    : currentPrice

                activeHoldingKeysByLocalAccount[localAccountId, default: []].insert(incoming.holdingKey)

                if let existingIdx = data.holdings.firstIndex(where: { $0.externalId == incoming.holdingKey }) {
                    data.holdings[existingIdx].accountId = localAccountId
                    data.holdings[existingIdx].symbol = incoming.symbol.uppercased()
                    data.holdings[existingIdx].name = incoming.name
                    data.holdings[existingIdx].assetClass = mappedClass
                    data.holdings[existingIdx].shares = shares
                    if incomingHasCostBasis {
                        data.holdings[existingIdx].averageCostBasis = incomingAvgCostBasis
                        data.holdings[existingIdx].hasCostBasis = true
                    } else if !data.holdings[existingIdx].hasCostBasis {
                        data.holdings[existingIdx].averageCostBasis = currentPrice
                    }
                    data.holdings[existingIdx].currentPrice = currentPrice
                    data.holdings[existingIdx].lastUpdated = now
                } else {
                    let holding = InvestmentHolding(
                        accountId: localAccountId,
                        symbol: incoming.symbol,
                        name: incoming.name,
                        assetClass: mappedClass,
                        shares: shares,
                        averageCostBasis: incomingAvgCostBasis,
                        currentPrice: currentPrice,
                        lastUpdated: now,
                        externalId: incoming.holdingKey,
                        hasCostBasis: incomingHasCostBasis
                    )
                    data.holdings.append(holding)
                }
                report.holdingsSyncedCount += 1
            }

            // Prune sold Plaid holdings only on accounts that reported fresh holdings in this feed.
            let syncedLocalAccountIds = Set(activeHoldingKeysByLocalAccount.keys)
            if !syncedLocalAccountIds.isEmpty {
                let staleHoldings = data.holdings.filter { holding in
                    guard let ext = holding.externalId, !ext.isEmpty else { return false }
                    guard syncedLocalAccountIds.contains(holding.accountId) else { return false }
                    return !(activeHoldingKeysByLocalAccount[holding.accountId]?.contains(ext) ?? false)
                }
                for stale in staleHoldings {
                    data.holdings.removeAll { $0.id == stale.id }
                    data.deletedRecordIds.insert(stale.id)
                }
            }
        }

        let dedup = WorkspaceMerger.deduplicateSyncedRecords(in: data)
        if dedup.removedCount > 0 {
            data = dedup.workspace
            report.deduplicatedCount += dedup.removedCount
        }

        data.transactions.sort { $0.date > $1.date }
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
