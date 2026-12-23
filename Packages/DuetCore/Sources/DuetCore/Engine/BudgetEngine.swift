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

        for tx in transactions where tx.kind == .expense {
            let txMonth = MonthKey(date: tx.date, calendar: calendar)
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
                let prevSpent = CurrencyFormatter.roundCents(prevSpendByCat[cat.id, default: 0])
                let prevDiff = baseLimit - prevSpent
                rollover = CurrencyFormatter.roundCents(item.startingRollover + prevDiff)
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
}
