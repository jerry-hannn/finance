import Foundation

/// Summary totals across all active category budgets for a month.
public struct MonthlyBudgetOverview: Equatable, Sendable {
    public let month: MonthKey
    public let totalEffectiveBudget: Decimal
    public let totalSpent: Decimal
    public let totalRemaining: Decimal
    public let idealPaceRatio: Double
    public let items: [BudgetProgress]

    public var progressRatio: Double {
        guard totalEffectiveBudget > 0 else { return 0 }
        let sp = NSDecimalNumber(decimal: totalSpent).doubleValue
        let lim = NSDecimalNumber(decimal: totalEffectiveBudget).doubleValue
        return sp / lim
    }

    /// Dollar delta relative to ideal linear pace today. Negative means under-pace (good!).
    public var paceDeltaAmount: Decimal {
        let idealSpend = CurrencyFormatter.roundCents(totalEffectiveBudget * Decimal(idealPaceRatio))
        return CurrencyFormatter.roundCents(totalSpent - idealSpend)
    }

    public var overallStatus: BudgetPaceStatus {
        if totalSpent > totalEffectiveBudget { return .overBudget }
        if progressRatio > idealPaceRatio + 0.08 { return .watchPace }
        return .onTrack
    }
}

/// Evaluates monthly category budgets with Monarch-style rollover and Copilot-style daily pacing,
/// automatically scaling limits to each partner's lens!
public enum BudgetEngine {

    /// Computes lens-adjusted budget limit for a category.
    public static func scaledLimit(
        for item: BudgetItem,
        category: FinanceCategory,
        lens: HouseholdLens,
        profile: CoupleProfile
    ) -> Decimal {
        switch lens {
        case .ours:
            return CurrencyFormatter.roundCents(item.monthlyLimit)
        case .partnerA:
            let ratio = category.defaultSplitMode == .incomeProportional
                ? profile.partnerAIncomeRatio
                : 0.5
            return CurrencyFormatter.roundCents(item.monthlyLimit * Decimal(ratio))
        case .partnerB:
            let ratio = category.defaultSplitMode == .incomeProportional
                ? profile.partnerBIncomeRatio
                : 0.5
            return CurrencyFormatter.roundCents(item.monthlyLimit * Decimal(ratio))
        }
    }

    /// Computes full budget progress for a month including previous-month rollover when enabled.
    public static func evaluateBudgets(
        for month: MonthKey,
        budgets: [BudgetItem],
        categories: [FinanceCategory],
        transactions: [Transaction],
        lens: HouseholdLens,
        profile: CoupleProfile,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> MonthlyBudgetOverview {
        let catMap = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        let idealPace = DateHelpers.idealPaceRatio(for: month, referenceDate: referenceDate, calendar: calendar)
        let prevMonth = month.previous

        var currentSpendByCat: [UUID: Decimal] = [:]
        var prevSpendByCat: [UUID: Decimal] = [:]
        var hasPriorHistory = false

        for tx in transactions where tx.kind == .expense {
            let txMonth = MonthKey(date: tx.date, calendar: calendar)
            if txMonth < month {
                hasPriorHistory = true
            }
            let eff = SplitEngine.effectiveAmount(for: tx, lens: lens, profile: profile)
            guard eff > 0 else { continue }
            if txMonth == month {
                currentSpendByCat[tx.categoryId, default: 0] += eff
            } else if txMonth == prevMonth {
                prevSpendByCat[tx.categoryId, default: 0] += eff
            }
        }

        var progresses: [BudgetProgress] = []
        var totalEffLimit: Decimal = 0
        var totalSpent: Decimal = 0

        for item in budgets {
            guard let cat = catMap[item.categoryId], !cat.isExcludedFromBudget else { continue }

            let baseLimit = scaledLimit(for: item, category: cat, lens: lens, profile: profile)
            let rollover: Decimal
            if item.rolloverEnabled {
                if hasPriorHistory {
                    let prevSpent = CurrencyFormatter.roundCents(prevSpendByCat[cat.id, default: 0])
                    let prevDiff = baseLimit - prevSpent
                    rollover = CurrencyFormatter.roundCents(item.startingRollover + prevDiff)
                } else {
                    rollover = CurrencyFormatter.roundCents(item.startingRollover)
                }
            } else {
                rollover = 0
            }

            let effectiveLimit = CurrencyFormatter.roundCents(max(0, baseLimit + rollover))
            let spent = CurrencyFormatter.roundCents(currentSpendByCat[cat.id, default: 0])
            let remaining = CurrencyFormatter.roundCents(effectiveLimit - spent)

            let ratio: Double
            if effectiveLimit > 0 {
                ratio = NSDecimalNumber(decimal: spent).doubleValue / NSDecimalNumber(decimal: effectiveLimit).doubleValue
            } else {
                ratio = spent > 0 ? 1.5 : 0
            }

            let status: BudgetPaceStatus
            if spent > effectiveLimit {
                status = .overBudget
            } else if ratio > idealPace + 0.12 && ratio > 0.25 {
                status = .watchPace
            } else {
                status = .onTrack
            }

            totalEffLimit += effectiveLimit
            totalSpent += spent

            progresses.append(
                BudgetProgress(
                    category: cat,
                    budgetItem: item,
                    baseLimit: baseLimit,
                    rolloverAmount: rollover,
                    effectiveLimit: effectiveLimit,
                    spent: spent,
                    remaining: remaining,
                    progressRatio: ratio,
                    idealPaceRatio: idealPace,
                    status: status
                )
            )
        }

        progresses.sort { lhs, rhs in
            if lhs.status != rhs.status {
                let rank: (BudgetPaceStatus) -> Int = { s in
                    switch s {
                    case .overBudget: return 0
                    case .watchPace: return 1
                    case .onTrack: return 2
                    }
                }
                return rank(lhs.status) < rank(rhs.status)
            }
            return lhs.progressRatio > rhs.progressRatio
        }

        return MonthlyBudgetOverview(
            month: month,
            totalEffectiveBudget: CurrencyFormatter.roundCents(totalEffLimit),
            totalSpent: CurrencyFormatter.roundCents(totalSpent),
            totalRemaining: CurrencyFormatter.roundCents(totalEffLimit - totalSpent),
            idealPaceRatio: idealPace,
            items: progresses
        )
    }

    /// Standard couples budget distribution weights summing to 1.0 across core spending categories.
    private static let starterWeights: [(categoryId: UUID, weight: Double, rollover: Bool)] = [
        (DefaultCategories.rentId, 0.42, false),
        (DefaultCategories.groceriesId, 0.13, true),
        (DefaultCategories.diningId, 0.09, false),
        (DefaultCategories.shoppingId, 0.06, false),
        (DefaultCategories.dateNightId, 0.04, true),
        (DefaultCategories.entertainmentId, 0.03, true),
        (DefaultCategories.utilitiesId, 0.05, false),
        (DefaultCategories.transitId, 0.05, false),
        (DefaultCategories.wellnessId, 0.04, false),
        (DefaultCategories.coffeeId, 0.03, false),
        (DefaultCategories.subscriptionsId, 0.03, false),
        (DefaultCategories.travelId, 0.03, true)
    ]

    /// Proportionally allocates a total monthly household budget across active categories so the sum matches `total` exactly.
    public static func suggestedAllocations(
        forTotal total: Decimal,
        categories: [FinanceCategory] = DefaultCategories.all
    ) -> [UUID: Decimal] {
        let wholeTotal = Int(NSDecimalNumber(decimal: max(0, total)).doubleValue.rounded())
        guard wholeTotal > 0 else { return [:] }

        let validIds = Set(categories.filter { !$0.isExcludedFromBudget && !$0.isIncome }.map(\.id))
        let activeWeights = starterWeights.filter { validIds.contains($0.categoryId) }
        guard !activeWeights.isEmpty else { return [:] }

        let weightSum = activeWeights.reduce(0.0) { $0 + $1.weight }
        guard weightSum > 0 else { return [:] }

        let step = wholeTotal >= 500 ? 10 : 1
        var allocations: [UUID: Int] = [:]
        var runningSum = 0

        for entry in activeWeights {
            let exact = Double(wholeTotal) * (entry.weight / weightSum)
            let rounded = Int((exact / Double(step)).rounded()) * step
            allocations[entry.categoryId] = rounded
            runningSum += rounded
        }

        // Absorb rounding difference into the highest-weight category so total matches to the exact dollar.
        let diff = wholeTotal - runningSum
        if diff != 0, let anchorId = activeWeights.first?.categoryId {
            allocations[anchorId] = max(0, (allocations[anchorId] ?? 0) + diff)
        }

        var result: [UUID: Decimal] = [:]
        for (id, value) in allocations where value > 0 {
            result[id] = Decimal(value)
        }
        return result
    }

    /// Builds `BudgetItem` records for a suggested monthly total.
    public static func makeSuggestedBudgets(
        forTotal total: Decimal,
        categories: [FinanceCategory] = DefaultCategories.all
    ) -> [BudgetItem] {
        let map = suggestedAllocations(forTotal: total, categories: categories)
        let rolloverMap = Dictionary(uniqueKeysWithValues: starterWeights.map { ($0.categoryId, $0.rollover) })
        return categories.compactMap { cat in
            guard let limit = map[cat.id], limit > 0 else { return nil }
            return BudgetItem(
                categoryId: cat.id,
                monthlyLimit: limit,
                rolloverEnabled: rolloverMap[cat.id] ?? false
            )
        }
    }
}
