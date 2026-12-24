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

        // Holdings: union by ID (and deduplicate synced Plaid holdings by externalId), prefer newer `lastUpdated`.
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

        return DuetWorkspaceData(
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
        let byId = mergeByTimestamp(
            local: local,
            remote: remote,
            deleted: deleted,
            id: \.id,
            timestamp: \.lastUpdated
        )
        var dedupedByExternal: [String: InvestmentHolding] = [:]
        var manual: [InvestmentHolding] = []
        for holding in byId {
            if let ext = holding.externalId, !ext.isEmpty {
                if let existing = dedupedByExternal[ext] {
                    if holding.lastUpdated > existing.lastUpdated {
                        dedupedByExternal[ext] = holding
                    }
                } else {
                    dedupedByExternal[ext] = holding
                }
            } else {
                manual.append(holding)
            }
        }
        return manual + Array(dedupedByExternal.values)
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
