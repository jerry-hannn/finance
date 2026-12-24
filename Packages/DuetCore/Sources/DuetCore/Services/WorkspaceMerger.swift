import Foundation

/// Deterministic record-level merger for two-phone CloudKit household sync.
/// Ensures concurrent edits from Partner A and Partner B (e.g., logging separate expenses or
/// swiping cards offline) merge cleanly without losing either partner's changes.
public enum WorkspaceMerger {

    public static func merge(local: DuetWorkspaceData, remote: DuetWorkspaceData) -> DuetWorkspaceData {
        let combinedDeleted = local.deletedRecordIds.union(remote.deletedRecordIds)

        // Profile: prefer the more recently modified workspace, keep device-local `activeUserRole`,
        // treat each phone as authoritative for its own partner's Solo Privacy setting,
        // and resolve `trackingStartDay` via its own last-write-wins timestamp so concurrent swipes never clobber it.
        var mergedProfile = remote.lastModifiedAt > local.lastModifiedAt ? remote.profile : local.profile
        mergedProfile.activeUserRole = local.profile.activeUserRole
        switch local.profile.activeUserRole {
        case .partnerA:
            mergedProfile.hidePartnerASoloDetails = local.profile.hidePartnerASoloDetails
            mergedProfile.hidePartnerBSoloDetails = remote.profile.hidePartnerBSoloDetails
        case .partnerB:
            mergedProfile.hidePartnerBSoloDetails = local.profile.hidePartnerBSoloDetails
            mergedProfile.hidePartnerASoloDetails = remote.profile.hidePartnerASoloDetails
        }

        switch (local.profile.trackingStartDayUpdatedAt, remote.profile.trackingStartDayUpdatedAt) {
        case let (localTs?, remoteTs?):
            if remoteTs > localTs {
                mergedProfile.trackingStartDay = remote.profile.trackingStartDay
                mergedProfile.trackingStartDayUpdatedAt = remoteTs
            } else {
                mergedProfile.trackingStartDay = local.profile.trackingStartDay
                mergedProfile.trackingStartDayUpdatedAt = localTs
            }
        case let (localTs?, nil):
            mergedProfile.trackingStartDay = local.profile.trackingStartDay
            mergedProfile.trackingStartDayUpdatedAt = localTs
        case let (nil, remoteTs?):
            mergedProfile.trackingStartDay = remote.profile.trackingStartDay
            mergedProfile.trackingStartDayUpdatedAt = remoteTs
        case (nil, nil):
            break
        }

        // Transactions: union by ID, resolve edits by `updatedAt` (with reaction union!), honor tombstones & trackingStartDay.
        let mergedTransactions = mergeTransactions(
            local: local.transactions,
            remote: remote.transactions,
            deleted: combinedDeleted
        ).filter { !mergedProfile.isBeforeTrackingStart($0.date) }

        // Accounts: union by ID, prefer newer `lastSyncedAt` and merge balance history points.
        let mergedAccounts = mergeAccounts(
            local: local.accounts,
            remote: remote.accounts,
            deleted: combinedDeleted
        )

        // Holdings: union by ID, prefer newer `lastUpdated`.
        let mergedHoldings = mergeHoldings(
            local: local.holdings,
            remote: remote.holdings,
            deleted: combinedDeleted
        )

        // Categories: union by ID.
        let mergedCategories = mergeUnion(
            local: local.categories,
            remote: remote.categories,
            deleted: combinedDeleted,
            id: \.id,
            preferRemoteOnTie: remote.lastModifiedAt > local.lastModifiedAt
        )

        // Settlements: union by ID, sorted newest first.
        let mergedSettlements = mergeUnion(
            local: local.settlements,
            remote: remote.settlements,
            deleted: combinedDeleted,
            id: \.id,
            preferRemoteOnTie: remote.lastModifiedAt > local.lastModifiedAt
        ).sorted { $0.date > $1.date }

        // Budgets: keyed by categoryId, tombstoned by BudgetItem.id so removing a budget never deletes the category.
        let mergedBudgets = mergeBudgets(
            local: local.budgets,
            remote: remote.budgets,
            deleted: combinedDeleted,
            preferRemote: remote.lastModifiedAt > local.lastModifiedAt
        )

        // Recurring: union by ID, prefer later `nextDueDate` or remote if newer.
        let mergedRecurring = mergeUnion(
            local: local.recurringItems,
            remote: remote.recurringItems,
            deleted: combinedDeleted,
            id: \.id,
            preferRemoteOnTie: remote.lastModifiedAt > local.lastModifiedAt
        )

        // Goals: union by ID, merging contribution logs and taking higher saved progress if concurrent.
        let mergedGoals = mergeGoals(
            local: local.goals,
            remote: remote.goals,
            deleted: combinedDeleted,
            preferRemote: remote.lastModifiedAt > local.lastModifiedAt
        )

        // Rules: union by ID.
        let mergedRules = mergeUnion(
            local: local.rules,
            remote: remote.rules,
            deleted: combinedDeleted,
            id: \.id,
            preferRemoteOnTie: remote.lastModifiedAt > local.lastModifiedAt
        )

        let rawMerged = DuetWorkspaceData(
            schemaVersion: max(local.schemaVersion, remote.schemaVersion),
            lastModifiedAt: max(local.lastModifiedAt, remote.lastModifiedAt),
            deletedRecordIds: combinedDeleted,
            profile: mergedProfile,
            accounts: mergedAccounts,
            holdings: mergedHoldings,
            categories: mergedCategories,
            transactions: mergedTransactions,
            settlements: mergedSettlements,
            budgets: mergedBudgets,
            recurringItems: mergedRecurring,
            goals: mergedGoals,
            rules: mergedRules
        )

        return deduplicateSyncedRecords(in: rawMerged).workspace
    }

    /// Deterministically collapses duplicate bank-synced Accounts (`externalProviderId`),
    /// Transactions (`externalId` and `pendingExternalId` -> `externalId` pairs), and
    /// Holdings (`externalId`) that can arise when two paired phones ingest the same bank feed
    /// concurrently under different local UUIDs. Remaps any account references and tombstones
    /// loser UUIDs so duplicates never resurrect across devices.
    public static func deduplicateSyncedRecords(
        in workspace: DuetWorkspaceData
    ) -> (workspace: DuetWorkspaceData, removedCount: Int) {
        var result = workspace
        var removedCount = 0

        // 1. Deduplicate Accounts sharing the same non-empty `externalProviderId`
        var canonicalAccountByExt: [String: Account] = [:]
        var manualAccounts: [Account] = []
        var accountIdRemap: [UUID: UUID] = [:]

        for account in result.accounts {
            guard let ext = account.externalProviderId, !ext.isEmpty else {
                manualAccounts.append(account)
                continue
            }
            if let existing = canonicalAccountByExt[ext] {
                let (winner, loser) = mergeDuplicateAccounts(existing, account)
                canonicalAccountByExt[ext] = winner
                accountIdRemap[loser.id] = winner.id
                result.deletedRecordIds.insert(loser.id)
                removedCount += 1
            } else {
                canonicalAccountByExt[ext] = account
            }
        }

        if !accountIdRemap.isEmpty {
            result.accounts = manualAccounts + canonicalAccountByExt.values.sorted { $0.id.uuidString < $1.id.uuidString }
            for idx in result.transactions.indices {
                if let mapped = accountIdRemap[result.transactions[idx].accountId] {
                    result.transactions[idx].accountId = mapped
                }
            }
            for idx in result.holdings.indices {
                if let mapped = accountIdRemap[result.holdings[idx].accountId] {
                    result.holdings[idx].accountId = mapped
                }
            }
            for idx in result.recurringItems.indices {
                if let mapped = accountIdRemap[result.recurringItems[idx].accountId] {
                    result.recurringItems[idx].accountId = mapped
                }
            }
        }

        // 2. Deduplicate Transactions sharing the same non-empty `externalId`
        var canonicalTxByExt: [String: Transaction] = [:]
        var manualTransactions: [Transaction] = []
        var txRemovedCount = 0

        for tx in result.transactions {
            guard let ext = tx.externalId, !ext.isEmpty else {
                manualTransactions.append(tx)
                continue
            }
            if let existing = canonicalTxByExt[ext] {
                let (winner, loserId) = mergeDuplicateTransactions(existing, tx)
                canonicalTxByExt[ext] = winner
                result.deletedRecordIds.insert(loserId)
                txRemovedCount += 1
            } else {
                canonicalTxByExt[ext] = tx
            }
        }

        // 2b. Collapse pending -> posted pairs where one phone upgraded pending to posted
        // while the other phone still had the older pending transaction under another UUID.
        let postedWithPendingLink = canonicalTxByExt.values.filter { tx in
            guard let pendingExt = tx.pendingExternalId, !pendingExt.isEmpty else { return false }
            return pendingExt != tx.externalId
        }
        for posted in postedWithPendingLink {
            guard let postedExt = posted.externalId,
                  let pendingExt = posted.pendingExternalId,
                  let stalePending = canonicalTxByExt[pendingExt],
                  let currentPosted = canonicalTxByExt[postedExt] else {
                continue
            }
            let (winner, loserId) = mergeDuplicateTransactions(currentPosted, stalePending)
            canonicalTxByExt.removeValue(forKey: pendingExt)
            canonicalTxByExt[postedExt] = winner
            result.deletedRecordIds.insert(loserId)
            txRemovedCount += 1
        }

        if txRemovedCount > 0 {
            removedCount += txRemovedCount
            result.transactions = (manualTransactions + Array(canonicalTxByExt.values))
                .sorted { $0.date > $1.date }
        }

        // 3. Deduplicate Holdings sharing the same non-empty `externalId`
        var canonicalHoldingByExt: [String: InvestmentHolding] = [:]
        var manualHoldings: [InvestmentHolding] = []
        var holdingRemoved = 0

        for holding in result.holdings {
            guard let ext = holding.externalId, !ext.isEmpty else {
                manualHoldings.append(holding)
                continue
            }
            if let existing = canonicalHoldingByExt[ext] {
                let pickIncoming: Bool
                if holding.lastUpdated != existing.lastUpdated {
                    pickIncoming = holding.lastUpdated > existing.lastUpdated
                } else {
                    pickIncoming = holding.id.uuidString < existing.id.uuidString
                }
                if pickIncoming {
                    result.deletedRecordIds.insert(existing.id)
                    canonicalHoldingByExt[ext] = holding
                } else {
                    result.deletedRecordIds.insert(holding.id)
                }
                holdingRemoved += 1
            } else {
                canonicalHoldingByExt[ext] = holding
            }
        }

        if holdingRemoved > 0 {
            removedCount += holdingRemoved
            result.holdings = manualHoldings + canonicalHoldingByExt.values.sorted { $0.id.uuidString < $1.id.uuidString }
        }

        return (result, removedCount)
    }

    private static func mergeDuplicateAccounts(_ lhs: Account, _ rhs: Account) -> (winner: Account, loser: Account) {
        let preferRhs: Bool
        if lhs.lastSyncedAt != rhs.lastSyncedAt {
            preferRhs = rhs.lastSyncedAt > lhs.lastSyncedAt
        } else if lhs.balanceHistory.count != rhs.balanceHistory.count {
            preferRhs = rhs.balanceHistory.count > lhs.balanceHistory.count
        } else {
            preferRhs = rhs.id.uuidString < lhs.id.uuidString
        }

        var winner = preferRhs ? rhs : lhs
        let loser = preferRhs ? lhs : rhs

        var historyById: [UUID: BalanceSnapshot] = [:]
        for snap in loser.balanceHistory { historyById[snap.id] = snap }
        for snap in winner.balanceHistory { historyById[snap.id] = snap }
        winner.balanceHistory = historyById.values.sorted { $0.date < $1.date }

        if winner.mask == nil { winner.mask = loser.mask }
        if winner.creditLimit == nil { winner.creditLimit = loser.creditLimit }
        if winner.plaidItemId == nil { winner.plaidItemId = loser.plaidItemId }

        return (winner, loser)
    }

    private static func mergeDuplicateTransactions(_ lhs: Transaction, _ rhs: Transaction) -> (winner: Transaction, loserId: UUID) {
        // Choose canonical ID & user-curated state (prefer reviewed copy over unreviewed; then newer updatedAt; deterministic UUID tie-break).
        let preferRhsForUserState: Bool
        if lhs.isReviewed != rhs.isReviewed {
            preferRhsForUserState = rhs.isReviewed
        } else if lhs.updatedAt != rhs.updatedAt {
            preferRhsForUserState = rhs.updatedAt > lhs.updatedAt
        } else if lhs.isPending != rhs.isPending {
            preferRhsForUserState = !rhs.isPending
        } else {
            preferRhsForUserState = rhs.id.uuidString < lhs.id.uuidString
        }

        var winner = preferRhsForUserState ? rhs : lhs
        let loser = preferRhsForUserState ? lhs : rhs

        // Always adopt posted bank facts (externalId, pending state, posted date, amount, merchant)
        // when one copy is posted and the other is still pending, while preserving the user's swipe decision!
        if winner.isPending && !loser.isPending {
            let previousPendingExt = winner.externalId
            winner.externalId = loser.externalId ?? winner.externalId
            winner.pendingExternalId = loser.pendingExternalId ?? previousPendingExt
            winner.isPending = false
            winner.amount = loser.amount
            winner.date = loser.date
            winner.merchant = loser.merchant
        } else if winner.pendingExternalId == nil, let otherPending = loser.pendingExternalId {
            winner.pendingExternalId = otherPending
        }

        // Union reactions, tags, and non-empty notes
        var reactionsById: [UUID: PartnerReaction] = [:]
        for r in loser.reactions { reactionsById[r.id] = r }
        for r in winner.reactions { reactionsById[r.id] = r }
        winner.reactions = reactionsById.values.sorted { $0.createdAt < $1.createdAt }

        if !loser.tags.isEmpty {
            let combinedTags = Array(Set(winner.tags).union(loser.tags)).sorted()
            winner.tags = combinedTags
        }
        if winner.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !loser.notes.isEmpty {
            winner.notes = loser.notes
        }
        winner.updatedAt = max(lhs.updatedAt, rhs.updatedAt)

        return (winner, loser.id)
    }

    private static func mergeTransactions(
        local: [Transaction],
        remote: [Transaction],
        deleted: Set<UUID>
    ) -> [Transaction] {
        var map: [UUID: Transaction] = [:]
        for tx in local where !deleted.contains(tx.id) {
            map[tx.id] = tx
        }
        for tx in remote where !deleted.contains(tx.id) {
            if let existing = map[tx.id] {
                var winner = tx.updatedAt > existing.updatedAt ? tx : existing
                // Always union partner notes/reactions from both devices
                var reactionsById: [UUID: PartnerReaction] = [:]
                for r in existing.reactions { reactionsById[r.id] = r }
                for r in tx.reactions { reactionsById[r.id] = r }
                winner.reactions = reactionsById.values.sorted { $0.createdAt < $1.createdAt }
                map[tx.id] = winner
            } else {
                map[tx.id] = tx
            }
        }
        return map.values.sorted { $0.date > $1.date }
    }

    private static func mergeAccounts(
        local: [Account],
        remote: [Account],
        deleted: Set<UUID>
    ) -> [Account] {
        var map: [UUID: Account] = [:]
        for a in local where !deleted.contains(a.id) { map[a.id] = a }
        for a in remote where !deleted.contains(a.id) {
            if let existing = map[a.id] {
                var winner = a.lastSyncedAt > existing.lastSyncedAt ? a : existing
                var historyById: [UUID: BalanceSnapshot] = [:]
                for snap in existing.balanceHistory { historyById[snap.id] = snap }
                for snap in a.balanceHistory { historyById[snap.id] = snap }
                winner.balanceHistory = historyById.values.sorted { $0.date < $1.date }
                map[a.id] = winner
            } else {
                map[a.id] = a
            }
        }
        return Array(map.values)
    }

    private static func mergeGoals(
        local: [FinancialGoal],
        remote: [FinancialGoal],
        deleted: Set<UUID>,
        preferRemote: Bool
    ) -> [FinancialGoal] {
        var map: [UUID: FinancialGoal] = [:]
        for g in local where !deleted.contains(g.id) { map[g.id] = g }
        for g in remote where !deleted.contains(g.id) {
            if let existing = map[g.id] {
                var winner = preferRemote ? g : existing
                var contribMap: [UUID: GoalContribution] = [:]
                for c in existing.contributions { contribMap[c.id] = c }
                for c in g.contributions { contribMap[c.id] = c }
                winner.contributions = contribMap.values.sorted { $0.date > $1.date }
                winner.currentAmount = max(existing.currentAmount, g.currentAmount)
                map[g.id] = winner
            } else {
                map[g.id] = g
            }
        }
        return Array(map.values)
    }

    private static func mergeBudgets(
        local: [BudgetItem],
        remote: [BudgetItem],
        deleted: Set<UUID>,
        preferRemote: Bool
    ) -> [BudgetItem] {
        var map: [UUID: BudgetItem] = [:]
        for item in local where !deleted.contains(item.id) {
            map[item.categoryId] = item
        }
        for item in remote where !deleted.contains(item.id) {
            if map[item.categoryId] == nil || preferRemote {
                map[item.categoryId] = item
            }
        }
        return Array(map.values)
    }

    private static func mergeHoldings(
        local: [InvestmentHolding],
        remote: [InvestmentHolding],
        deleted: Set<UUID>
    ) -> [InvestmentHolding] {
        mergeByTimestamp(
            local: local,
            remote: remote,
            deleted: deleted,
            id: \.id,
            timestamp: \.lastUpdated
        )
    }

    private static func mergeByTimestamp<T>(
        local: [T],
        remote: [T],
        deleted: Set<UUID>,
        id: KeyPath<T, UUID>,
        timestamp: KeyPath<T, Date>
    ) -> [T] {
        var map: [UUID: T] = [:]
        for item in local where !deleted.contains(item[keyPath: id]) {
            map[item[keyPath: id]] = item
        }
        for item in remote where !deleted.contains(item[keyPath: id]) {
            if let existing = map[item[keyPath: id]] {
                if item[keyPath: timestamp] > existing[keyPath: timestamp] {
                    map[item[keyPath: id]] = item
                }
            } else {
                map[item[keyPath: id]] = item
            }
        }
        return Array(map.values)
    }

    private static func mergeUnion<T, K: Hashable>(
        local: [T],
        remote: [T],
        deleted: Set<UUID>,
        id: KeyPath<T, K>,
        preferRemoteOnTie: Bool
    ) -> [T] {
        var map: [K: T] = [:]
        for item in local {
            if let uuid = item[keyPath: id] as? UUID, deleted.contains(uuid) { continue }
            map[item[keyPath: id]] = item
        }
        for item in remote {
            if let uuid = item[keyPath: id] as? UUID, deleted.contains(uuid) { continue }
            if map[item[keyPath: id]] == nil || preferRemoteOnTie {
                map[item[keyPath: id]] = item
            }
        }
        return Array(map.values)
    }
}
