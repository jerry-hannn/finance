import Foundation

/// Generates Gen-Z-resonant Couple Vibe Scores, actionable insights, and monthly "Money Date" wrapped reports.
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

        // Biggest non-rent splurge makes Money Date fun & relatable.
        let biggestSplurge = monthExpenses
            .filter { $0.categoryId != DefaultCategories.rentId }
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

        // Compute Vibe Score (0...100):
        // - Savings rate contribution (0..35)
        // - Budget adherence (0..25)
        // - Review hygiene & sync (0..15)
        // - Settle-up harmony (0..15)
        // - Shared goal momentum (0..10)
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
                return ("Main Character Energy ✨", "You two are stacked, synced, and effortlessly on pace.")
            case 70...84:
                return ("Locked In & Thriving 🌊", "Strong savings rhythm with room for fun dates.")
            case 55...69:
                return ("Chill Progress 🪴", "Mostly balanced — one quick budget tune-up puts you ahead.")
            default:
                return ("Reset & Rebalance 💫", "Spendy month! Grab iced coffees and run a 10-min Money Date.")
            }
        }()

        // Build playful, genuinely useful insights.
        var insights: [MoneyInsight] = []

        if cashflow.savingsRatePercent >= 20 {
            insights.append(MoneyInsight(
                id: "savings-rate",
                emoji: "🚀",
                title: "\(CurrencyFormatter.formatPercent(cashflow.savingsRatePercent, decimals: 0)) Savings Rate",
                detail: "You pocketed \(CurrencyFormatter.formatWhole(cashflow.netSavings, currencyCode: profile.currencyCode)) together in \(month.shortTitle).",
                tone: .hype
            ))
        } else if cashflow.income > 0 {
            insights.append(MoneyInsight(
                id: "savings-rate",
                emoji: "💡",
                title: "Savings Rate: \(CurrencyFormatter.formatPercent(cashflow.savingsRatePercent, decimals: 0))",
                detail: "Trimming 1–2 splurges could push you past 20% next month.",
                tone: .headsUp
            ))
        }

        if noSpendDays >= 3 {
            insights.append(MoneyInsight(
                id: "no-spend",
                emoji: "🔥",
                title: "\(noSpendDays) No-Spend Days",
                detail: "Quiet wallet days add up fast toward your shared goals.",
                tone: .hype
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
                emoji: "🎧",
                title: "\(CurrencyFormatter.formatWhole(recSummary.totalMonthlySubscriptions, currencyCode: profile.currencyCode))/mo in Subscriptions",
                detail: "That's \(CurrencyFormatter.formatWhole(recSummary.totalAnnualSubscriptions, currencyCode: profile.currencyCode))/yr — worth a 2-minute keep-or-cut check.",
                tone: .chill
            ))
        }

        if treatsGiven > 0 {
            insights.append(MoneyInsight(
                id: "treats",
                emoji: "💝",
                title: "\(treatsGiven) Partner Treat\(treatsGiven == 1 ? "" : "s") Logged",
                detail: "Generosity > keeping score on every latte.",
                tone: .hype
            ))
        }

        if let hottest = budgetOverview.items.first(where: { $0.status == .overBudget || $0.status == .watchPace }) {
            insights.append(MoneyInsight(
                id: "budget-watch",
                emoji: hottest.category.emoji,
                title: "\(hottest.category.name) is \(hottest.status.label)",
                detail: "\(CurrencyFormatter.formatWhole(hottest.spent, currencyCode: profile.currencyCode)) of \(CurrencyFormatter.formatWhole(hottest.effectiveLimit, currencyCode: profile.currencyCode)) used.",
                tone: .headsUp
            ))
        }

        let prompt: String
        if let firstGoal = goals.first(where: { !$0.isCompleted }) {
            prompt = "What's one easy swap this month to add +$150 to \(firstGoal.emoji) \(firstGoal.name)?"
        } else {
            prompt = "What's one splurge we loved this month and one we'd totally skip next month?"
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
