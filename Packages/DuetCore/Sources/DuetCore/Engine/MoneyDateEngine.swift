import Foundation

/// Generates Couple Sync Scores, actionable insights, and monthly "Money Date" review reports.
public enum MoneyDateEngine {

    public static func generateReport(
        for month: MonthKey,
        profile: CoupleProfile,
        accounts: [Account],
        transactions: [Transaction],
        settlements: [Settlement],
        categories: [FinanceCategory],
        budgets: [BudgetItem],
        recurring: [RecurringItem],
        goals: [FinancialGoal],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> MoneyDateReport {
        let cashflow = FinanceAnalyticsEngine.cashflowSummary(
            for: month,
            transactions: transactions,
            categories: categories,
            lens: .ours,
            profile: profile,
            calendar: calendar
        )

        let budgetOverview = BudgetEngine.evaluateBudgets(
            for: month,
            budgets: budgets,
            categories: categories,
            transactions: transactions,
            lens: .ours,
            profile: profile,
            referenceDate: referenceDate,
            calendar: calendar
        )

        let breakdown = FinanceAnalyticsEngine.categoryBreakdown(
            for: month,
            transactions: transactions,
            categories: categories,
            lens: .ours,
            profile: profile,
            calendar: calendar
        )

        let timeline = FinanceAnalyticsEngine.netWorthTimeline(
            accounts: accounts,
            lens: .ours,
            monthsBack: 2,
            referenceDate: referenceDate,
            calendar: calendar
        )
        let nwEnd = timeline.last?.netWorth ?? FinanceAnalyticsEngine.netWorthSnapshot(accounts: accounts, lens: .ours).netWorth
        let nwStart = timeline.first?.netWorth ?? nwEnd
        let nwDelta = CurrencyFormatter.roundCents(nwEnd - nwStart)

        let balanceSummary = SplitEngine.computeBalanceSummary(
            transactions: transactions,
            settlements: settlements,
            profile: profile
        )

        let excludedIds = Set(categories.filter(\.isExcludedFromBudget).map(\.id))
        let monthExpenses = transactions.filter {
            $0.kind == .expense
            && !excludedIds.contains($0.categoryId)
            && DateHelpers.isSameMonth($0.date, month: month, calendar: calendar)
        }

        let sharedSpendTotal = monthExpenses
            .filter { $0.split.mode.isSharedExperience }
            .reduce(Decimal(0)) { $0 + $1.amount }

        let treatsGiven = monthExpenses.filter { $0.split.mode == .treat }.count

        // Largest non-rent, non-private expense for the monthly recap.
        let biggestSplurge = monthExpenses
            .filter { $0.categoryId != DefaultCategories.rentId && !profile.isTransactionMaskedForActiveViewer($0) }
            .max(by: { $0.amount < $1.amount })

        // Count no-spend days up to referenceDate (or full month if past).
        let currentMonth = MonthKey(date: referenceDate, calendar: calendar)
        let elapsedDays: Int
        if month < currentMonth {
            elapsedDays = month.daysInMonth(calendar: calendar)
        } else if month > currentMonth {
            elapsedDays = 0
        } else {
            elapsedDays = DateHelpers.dayOfMonth(for: referenceDate, calendar: calendar)
        }
        let spendDays = Set(monthExpenses.map { DateHelpers.dayOfMonth(for: $0.date, calendar: calendar) })
        let noSpendDays = max(0, elapsedDays - spendDays.filter { $0 <= elapsedDays }.count)

        var score = 45.0
        if cashflow.income > 0 {
            score += min(max(cashflow.savingsRatePercent, -10), 35)
        }
        if budgetOverview.totalEffectiveBudget > 0 {
            if budgetOverview.overallStatus == .onTrack { score += 18 }
            else if budgetOverview.overallStatus == .watchPace { score += 8 }
            else { score -= 6 }
        }
        let unreviewedCount = monthExpenses.filter { !$0.isReviewed }.count
        if unreviewedCount == 0 { score += 10 }
        else if unreviewedCount <= 3 { score += 5 }
        if balanceSummary.isAllSquare || balanceSummary.amountOwed < 200 { score += 7 }
        if !goals.isEmpty { score += 5 }

        let finalScore = min(max(Int(score.rounded()), 20), 99)

        let (vibeTitle, vibeSubtitle): (String, String) = {
            switch finalScore {
            case 85...99:
                return ("In Sync", "Strong savings rate, steady budgets, and clear shared splits.")
            case 70...84:
                return ("Strong Momentum", "Healthy cashflow rhythm with room left in discretionary budgets.")
            case 55...69:
                return ("Steady Pace", "Mostly balanced. A quick budget tune-up will put you ahead.")
            default:
                return ("Time to Reset", "Higher-spend month. Take ten minutes to review and rebalance.")
            }
        }()

        var insights: [MoneyInsight] = []

        if cashflow.savingsRatePercent >= 20 {
            insights.append(MoneyInsight(
                id: "savings-rate",
                iconName: "arrow.up.right",
                title: "\(CurrencyFormatter.formatPercent(cashflow.savingsRatePercent, decimals: 0)) Savings Rate",
                detail: "Saved \(CurrencyFormatter.formatWhole(cashflow.netSavings, currencyCode: profile.currencyCode)) together in \(month.shortTitle).",
                tone: .positive
            ))
        } else if cashflow.income > 0 {
            insights.append(MoneyInsight(
                id: "savings-rate",
                iconName: "chart.line.uptrend.xyaxis",
                title: "Savings Rate: \(CurrencyFormatter.formatPercent(cashflow.savingsRatePercent, decimals: 0))",
                detail: "Trimming one or two discretionary purchases could move you above 20%.",
                tone: .caution
            ))
        }

        if noSpendDays >= 3 {
            insights.append(MoneyInsight(
                id: "no-spend",
                iconName: "calendar",
                title: "\(noSpendDays) No-Spend Days",
                detail: "Zero-spend days kept daily average spending well under pace.",
                tone: .positive
            ))
        }

        let recSummary = RecurringEngine.summary(
            items: recurring,
            lens: .ours,
            profile: profile,
            referenceDate: referenceDate,
            calendar: calendar
        )
        if recSummary.totalMonthlySubscriptions > 0 {
            insights.append(MoneyInsight(
                id: "subs-audit",
                iconName: "repeat",
                title: "\(CurrencyFormatter.formatWhole(recSummary.totalMonthlySubscriptions, currencyCode: profile.currencyCode))/mo in Subscriptions",
                detail: "Annualized at \(CurrencyFormatter.formatWhole(recSummary.totalAnnualSubscriptions, currencyCode: profile.currencyCode))/yr across shared and solo plans.",
                tone: .neutral
            ))
        }

        if treatsGiven > 0 {
            insights.append(MoneyInsight(
                id: "treats",
                iconName: "gift",
                title: "\(treatsGiven) Partner Treat\(treatsGiven == 1 ? "" : "s") Logged",
                detail: "Shared moments logged with zero split balance owed.",
                tone: .positive
            ))
        }

        if let hottest = budgetOverview.items.first(where: { $0.status == .overBudget || $0.status == .watchPace }) {
            insights.append(MoneyInsight(
                id: "budget-watch",
                iconName: hottest.category.iconName,
                title: "\(hottest.category.name) is \(hottest.status.label)",
                detail: "\(CurrencyFormatter.formatWhole(hottest.spent, currencyCode: profile.currencyCode)) of \(CurrencyFormatter.formatWhole(hottest.effectiveLimit, currencyCode: profile.currencyCode)) used.",
                tone: .caution
            ))
        }

        let prompt: String
        if let firstGoal = goals.first(where: { !$0.isCompleted }) {
            prompt = "What is one small adjustment this month to put an extra $150 toward \(firstGoal.name)?"
        } else {
            prompt = "Which purchase felt most worth it this month, and which one would you skip next month?"
        }

        return MoneyDateReport(
            month: month,
            vibeScore: finalScore,
            vibeTitle: vibeTitle,
            vibeSubtitle: vibeSubtitle,
            totalIncome: cashflow.income,
            totalSpending: cashflow.spending,
            netSaved: cashflow.netSavings,
            savingsRatePercent: cashflow.savingsRatePercent,
            netWorthEnd: nwEnd,
            netWorthDelta: nwDelta,
            sharedSpendTotal: CurrencyFormatter.roundCents(sharedSpendTotal),
            topCategory: breakdown.first?.category,
            topCategoryAmount: breakdown.first?.amount ?? 0,
            biggestSplurge: biggestSplurge,
            noSpendDays: noSpendDays,
            treatsGiven: treatsGiven,
            balanceSummary: balanceSummary,
            insights: insights,
            suggestedMoneyDatePrompt: prompt
        )
    }
}
