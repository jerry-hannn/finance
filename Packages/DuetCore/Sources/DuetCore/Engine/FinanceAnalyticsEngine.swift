import Foundation

/// A point on Copilot-style cumulative spending pace charts.
public struct SpendingPacePoint: Identifiable, Equatable, Sendable {
    public var id: Int { day }
    public let day: Int
    public let actualCumulative: Decimal?
    public let idealCumulative: Decimal
    public let previousMonthCumulative: Decimal

    public init(day: Int, actualCumulative: Decimal?, idealCumulative: Decimal, previousMonthCumulative: Decimal) {
        self.day = day
        self.actualCumulative = actualCumulative
        self.idealCumulative = idealCumulative
        self.previousMonthCumulative = previousMonthCumulative
    }
}

/// Net worth time series point.
public struct NetWorthPoint: Identifiable, Equatable, Sendable {
    public var id: Date { date }
    public let date: Date
    public let assets: Decimal
    public let liabilities: Decimal
    public var netWorth: Decimal { assets - liabilities }

    public init(date: Date, assets: Decimal, liabilities: Decimal) {
        self.date = date
        self.assets = assets
        self.liabilities = liabilities
    }
}

/// Monthly cashflow summary (Monarch-style Cash Flow).
public struct CashflowSummary: Identifiable, Equatable, Sendable {
    public var id: String { month.id }
    public let month: MonthKey
    public let income: Decimal
    public let spending: Decimal
    /// Contributions categorized under Investments (tracked separately, never counted as monthly spending).
    public let invested: Decimal
    public var netSavings: Decimal { income - spending }
    public var savingsRatePercent: Double {
        guard income > 0 else { return 0 }
        let net = NSDecimalNumber(decimal: netSavings).doubleValue
        let inc = NSDecimalNumber(decimal: income).doubleValue
        return (net / inc) * 100.0
    }

    public init(month: MonthKey, income: Decimal, spending: Decimal, invested: Decimal = 0) {
        self.month = month
        self.income = CurrencyFormatter.roundCents(income)
        self.spending = CurrencyFormatter.roundCents(spending)
        self.invested = CurrencyFormatter.roundCents(invested)
    }
}

/// Spending aggregation for a single category.
public struct CategorySpendBreakdown: Identifiable, Equatable, Sendable {
    public var id: UUID { category.id }
    public let category: FinanceCategory
    public let amount: Decimal
    public let transactionCount: Int
    public let shareOfTotal: Double

    public init(category: FinanceCategory, amount: Decimal, transactionCount: Int, shareOfTotal: Double) {
        self.category = category
        self.amount = amount
        self.transactionCount = transactionCount
        self.shareOfTotal = shareOfTotal
    }
}

/// Net worth totals snapshot.
public struct NetWorthSnapshot: Equatable, Sendable {
    public let totalAssets: Decimal
    public let totalLiabilities: Decimal
    public var netWorth: Decimal { totalAssets - totalLiabilities }
    public let liquidCash: Decimal
    public let totalInvestments: Decimal
    public let creditCardDebt: Decimal
    public let totalCreditLimit: Decimal

    public var overallCreditUtilization: Double {
        guard totalCreditLimit > 0 else { return 0 }
        let debt = NSDecimalNumber(decimal: creditCardDebt).doubleValue
        let limit = NSDecimalNumber(decimal: totalCreditLimit).doubleValue
        return debt / limit
    }
}

/// Core analytics engine powering Copilot-style spending pace, Monarch-style cashflow,
/// and lens-aware net worth tracking.
public enum FinanceAnalyticsEngine {

    public static func netWorthSnapshot(
        accounts: [Account],
        lens: HouseholdLens
    ) -> NetWorthSnapshot {
        var assets: Decimal = 0
        var liabilities: Decimal = 0
        var cash: Decimal = 0
        var investments: Decimal = 0
        var ccDebt: Decimal = 0
        var ccLimit: Decimal = 0

        for account in accounts where !account.isHidden {
            let weight: Decimal
            switch lens {
            case .ours:
                weight = 1
            case .partnerA:
                switch account.ownership {
                case .partnerA: weight = 1
                case .joint: weight = Decimal(string: "0.5")!
                case .partnerB: weight = 0
                }
            case .partnerB:
                switch account.ownership {
                case .partnerB: weight = 1
                case .joint: weight = Decimal(string: "0.5")!
                case .partnerA: weight = 0
                }
            }
            guard weight > 0 else { continue }

            let scaledBalance = CurrencyFormatter.roundCents(abs(account.balance) * weight)
            if account.type.isLiability {
                liabilities += scaledBalance
                if account.type == .creditCard {
                    ccDebt += scaledBalance
                    if let limit = account.creditLimit {
                        ccLimit += CurrencyFormatter.roundCents(limit * weight)
                    }
                }
            } else {
                assets += scaledBalance
                if account.type == .checking || account.type == .savings || account.type == .cash {
                    cash += scaledBalance
                } else if account.type.isInvestmentType {
                    investments += scaledBalance
                }
            }
        }

        return NetWorthSnapshot(
            totalAssets: CurrencyFormatter.roundCents(assets),
            totalLiabilities: CurrencyFormatter.roundCents(liabilities),
            liquidCash: CurrencyFormatter.roundCents(cash),
            totalInvestments: CurrencyFormatter.roundCents(investments),
            creditCardDebt: CurrencyFormatter.roundCents(ccDebt),
            totalCreditLimit: CurrencyFormatter.roundCents(ccLimit)
        )
    }

    /// Generates a monthly net worth history timeline by aggregating each account's closest snapshot.
    public static func netWorthTimeline(
        accounts: [Account],
        lens: HouseholdLens,
        monthsBack: Int = 6,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [NetWorthPoint] {
        let visibleAccounts = accounts.filter { !$0.isHidden }
        let currentMonth = MonthKey(date: referenceDate, calendar: calendar)
        var points: [NetWorthPoint] = []

        for offset in stride(from: -(monthsBack - 1), through: 0, by: 1) {
            let mk = currentMonth.addingMonths(offset, calendar: calendar)
            let sampleDate: Date
            if offset == 0 {
                sampleDate = referenceDate
            } else {
                let days = mk.daysInMonth(calendar: calendar)
                sampleDate = DateHelpers.date(year: mk.year, month: mk.month, day: days, calendar: calendar)
            }

            var assets: Decimal = 0
            var liabilities: Decimal = 0

            for account in visibleAccounts {
                let weight: Decimal
                switch lens {
                case .ours: weight = 1
                case .partnerA:
                    weight = account.ownership == .partnerA ? 1 : (account.ownership == .joint ? Decimal(string: "0.5")! : 0)
                case .partnerB:
                    weight = account.ownership == .partnerB ? 1 : (account.ownership == .joint ? Decimal(string: "0.5")! : 0)
                }
                guard weight > 0 else { continue }

                let balanceAtDate = historicalBalance(for: account, at: sampleDate)
                let scaled = CurrencyFormatter.roundCents(abs(balanceAtDate) * weight)
                if account.type.isLiability {
                    liabilities += scaled
                } else {
                    assets += scaled
                }
            }

            points.append(NetWorthPoint(date: sampleDate, assets: assets, liabilities: liabilities))
        }

        return points
    }

    private static func historicalBalance(for account: Account, at targetDate: Date) -> Decimal {
        let sorted = account.balanceHistory.sorted { $0.date < $1.date }
        guard !sorted.isEmpty else { return account.balance }
        if let prior = sorted.last(where: { $0.date <= targetDate }) {
            return prior.balance
        }
        return sorted.first!.balance
    }

    /// Computes cashflow summary for a single month under a HouseholdLens.
    public static func cashflowSummary(
        for month: MonthKey,
        transactions: [Transaction],
        categories: [FinanceCategory],
        lens: HouseholdLens,
        profile: CoupleProfile,
        calendar: Calendar = .current
    ) -> CashflowSummary {
        let excludedCategoryIds = Set(categories.filter { $0.isExcludedFromBudget && !$0.isIncome }.map(\.id))
        let investmentCategoryIds = Set(
            categories.filter { $0.id == DefaultCategories.investmentsId }.map(\.id)
        ).union([DefaultCategories.investmentsId])

        var income: Decimal = 0
        var spending: Decimal = 0
        var invested: Decimal = 0

        for tx in transactions where DateHelpers.isSameMonth(tx.date, month: month, calendar: calendar) {
            if investmentCategoryIds.contains(tx.categoryId) {
                let belongsToLens: Bool = {
                    switch lens {
                    case .ours: return true
                    case .partnerA: return tx.paidBy == .partnerA
                    case .partnerB: return tx.paidBy == .partnerB
                    }
                }()
                if belongsToLens {
                    invested += CurrencyFormatter.roundCents(tx.amount)
                }
                continue
            }

            if tx.kind == .income {
                income += SplitEngine.effectiveAmount(for: tx, lens: lens, profile: profile)
            } else if tx.kind == .expense && !excludedCategoryIds.contains(tx.categoryId) {
                spending += SplitEngine.effectiveAmount(for: tx, lens: lens, profile: profile)
            }
        }

        return CashflowSummary(month: month, income: income, spending: spending, invested: invested)
    }

    /// Computes multi-month cashflow history (e.g., last 6 months).
    public static func cashflowHistory(
        endingAt month: MonthKey,
        count: Int = 6,
        transactions: [Transaction],
        categories: [FinanceCategory],
        lens: HouseholdLens,
        profile: CoupleProfile,
        calendar: Calendar = .current
    ) -> [CashflowSummary] {
        stride(from: -(count - 1), through: 0, by: 1).map { offset in
            let target = month.addingMonths(offset, calendar: calendar)
            return cashflowSummary(
                for: target,
                transactions: transactions,
                categories: categories,
                lens: lens,
                profile: profile,
                calendar: calendar
            )
        }
    }

    /// Category breakdown sorted descending by spend for a given month and lens.
    public static func categoryBreakdown(
        for month: MonthKey,
        transactions: [Transaction],
        categories: [FinanceCategory],
        lens: HouseholdLens,
        profile: CoupleProfile,
        calendar: Calendar = .current
    ) -> [CategorySpendBreakdown] {
        let catMap = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        var totals: [UUID: (Decimal, Int)] = [:]
        var grandTotal: Decimal = 0

        for tx in transactions where tx.kind == .expense && DateHelpers.isSameMonth(tx.date, month: month, calendar: calendar) {
            if let cat = catMap[tx.categoryId], cat.isExcludedFromBudget { continue }
            let eff = SplitEngine.effectiveAmount(for: tx, lens: lens, profile: profile)
            guard eff > 0 else { continue }
            let existing = totals[tx.categoryId] ?? (0, 0)
            totals[tx.categoryId] = (existing.0 + eff, existing.1 + 1)
            grandTotal += eff
        }

        let grandDouble = NSDecimalNumber(decimal: grandTotal).doubleValue
        return totals.compactMap { (catId, value) -> CategorySpendBreakdown? in
            guard let cat = catMap[catId] else { return nil }
            let share = grandDouble > 0 ? NSDecimalNumber(decimal: value.0).doubleValue / grandDouble : 0
            return CategorySpendBreakdown(
                category: cat,
                amount: CurrencyFormatter.roundCents(value.0),
                transactionCount: value.1,
                shareOfTotal: share
            )
        }
        .sorted { $0.amount > $1.amount }
    }

    /// Copilot-style cumulative daily spending pace curve vs ideal budget line and previous month ghost line.
    public static func spendingPaceSeries(
        for month: MonthKey,
        totalBudget: Decimal,
        transactions: [Transaction],
        categories: [FinanceCategory],
        lens: HouseholdLens,
        profile: CoupleProfile,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [SpendingPacePoint] {
        let excludedIds = Set(categories.filter { $0.isExcludedFromBudget }.map(\.id))
        let totalDays = month.daysInMonth(calendar: calendar)
        let prevMonth = month.previous
        let currentMonth = MonthKey(date: referenceDate, calendar: calendar)
        let cutoffDay: Int
        if month < currentMonth {
            cutoffDay = totalDays
        } else if month > currentMonth {
            cutoffDay = 0
        } else {
            cutoffDay = min(DateHelpers.dayOfMonth(for: referenceDate, calendar: calendar), totalDays)
        }

        var dailyCurrent: [Int: Decimal] = [:]
        var dailyPrev: [Int: Decimal] = [:]

        for tx in transactions where tx.kind == .expense && !excludedIds.contains(tx.categoryId) {
            let txMonth = MonthKey(date: tx.date, calendar: calendar)
            let day = DateHelpers.dayOfMonth(for: tx.date, calendar: calendar)
            let eff = SplitEngine.effectiveAmount(for: tx, lens: lens, profile: profile)
            guard eff > 0 else { continue }

            if txMonth == month {
                dailyCurrent[day, default: 0] += eff
            } else if txMonth == prevMonth {
                let clampedDay = min(day, totalDays)
                dailyPrev[clampedDay, default: 0] += eff
            }
        }

        var points: [SpendingPacePoint] = []
        var cumCurrent: Decimal = 0
        var cumPrev: Decimal = 0

        for day in 1...totalDays {
            cumCurrent += dailyCurrent[day, default: 0]
            cumPrev += dailyPrev[day, default: 0]
            let ideal = CurrencyFormatter.roundCents(totalBudget * Decimal(day) / Decimal(totalDays))
            let actual: Decimal? = day <= cutoffDay ? CurrencyFormatter.roundCents(cumCurrent) : nil
            points.append(
                SpendingPacePoint(
                    day: day,
                    actualCumulative: actual,
                    idealCumulative: ideal,
                    previousMonthCumulative: CurrencyFormatter.roundCents(cumPrev)
                )
            )
        }

        return points
    }
}
