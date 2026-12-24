import XCTest
@testable import DuetCore

final class BudgetAndAnalyticsTests: XCTestCase {

    func testBudgetRolloverCarriesUnspentFromPreviousMonth() {
        let profile = CoupleProfile()
        let acctId = UUID()
        let dec2026 = MonthKey(year: 2026, month: 12)
        let refDate = DateHelpers.date(year: 2026, month: 12, day: 15)

        let budgets = [
            BudgetItem(categoryId: DefaultCategories.groceriesId, monthlyLimit: 500, rolloverEnabled: true)
        ]

        // November spent $350 of $500 => +$150 rollover into December => Effective December limit = $650.
        // December spent $300 => $350 remaining.
        let txs = [
            Transaction(date: DateHelpers.date(year: 2026, month: 11, day: 10), merchant: "TJ", amount: 350, categoryId: DefaultCategories.groceriesId, accountId: acctId, paidBy: .partnerA, split: .even),
            Transaction(date: DateHelpers.date(year: 2026, month: 12, day: 5), merchant: "TJ", amount: 300, categoryId: DefaultCategories.groceriesId, accountId: acctId, paidBy: .partnerA, split: .even)
        ]

        let overview = BudgetEngine.evaluateBudgets(
            for: dec2026,
            budgets: budgets,
            categories: DefaultCategories.all,
            transactions: txs,
            lens: .ours,
            profile: profile,
            referenceDate: refDate
        )

        XCTAssertEqual(overview.items.count, 1)
        let grocery = overview.items[0]
        XCTAssertEqual(grocery.baseLimit, 500)
        XCTAssertEqual(grocery.rolloverAmount, 150)
        XCTAssertEqual(grocery.effectiveLimit, 650)
        XCTAssertEqual(grocery.spent, 300)
        XCTAssertEqual(grocery.remaining, 350)
        XCTAssertEqual(grocery.status, .onTrack)
    }

    func testLensFilteringComputesTrueEconomicCostWithoutDoubleCounting() {
        let profile = CoupleProfile(
            partnerA: Partner(role: .partnerA, name: "Alex", initials: "A", accentHex: "#34D399", monthlyNetIncome: 5000),
            partnerB: Partner(role: .partnerB, name: "Maya", initials: "M", accentHex: "#A78BFA", monthlyNetIncome: 5000)
        )
        let acctId = UUID()
        let month = MonthKey(year: 2026, month: 12)
        let tx = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 4),
            merchant: "Trader Joe's",
            amount: 160,
            categoryId: DefaultCategories.groceriesId,
            accountId: acctId,
            paidBy: .partnerA,
            split: .even
        )

        let ours = FinanceAnalyticsEngine.cashflowSummary(for: month, transactions: [tx], categories: DefaultCategories.all, lens: .ours, profile: profile)
        let alex = FinanceAnalyticsEngine.cashflowSummary(for: month, transactions: [tx], categories: DefaultCategories.all, lens: .partnerA, profile: profile)
        let maya = FinanceAnalyticsEngine.cashflowSummary(for: month, transactions: [tx], categories: DefaultCategories.all, lens: .partnerB, profile: profile)

        XCTAssertEqual(ours.spending, 160)
        XCTAssertEqual(alex.spending, 80)
        XCTAssertEqual(maya.spending, 80)
    }

    func testNetWorthSnapshotSplitsJointAccountsAcrossIndividualLenses() {
        let accounts = [
            Account(name: "Joint HYSA", institution: "SoFi", type: .savings, ownership: .joint, balance: 10000),
            Account(name: "Alex Checking", institution: "Chase", type: .checking, ownership: .partnerA, balance: 2000),
            Account(name: "Alex Card", institution: "Chase", type: .creditCard, ownership: .partnerA, balance: 500, creditLimit: 5000),
            Account(name: "Maya Loan", institution: "Nelnet", type: .loan, ownership: .partnerB, balance: 3000)
        ]

        let ours = FinanceAnalyticsEngine.netWorthSnapshot(accounts: accounts, lens: .ours)
        let alex = FinanceAnalyticsEngine.netWorthSnapshot(accounts: accounts, lens: .partnerA)
        let maya = FinanceAnalyticsEngine.netWorthSnapshot(accounts: accounts, lens: .partnerB)

        XCTAssertEqual(ours.totalAssets, 12000)
        XCTAssertEqual(ours.totalLiabilities, 3500)
        XCTAssertEqual(ours.netWorth, 8500)
        XCTAssertEqual(ours.overallCreditUtilization, 0.10, accuracy: 0.001)

        // Alex: 5000 (half joint) + 2000 - 500 = 6500
        XCTAssertEqual(alex.netWorth, 6500)
        // Maya: 5000 (half joint) - 3000 = 2000
        XCTAssertEqual(maya.netWorth, 2000)
    }

    func testSpendingPaceCurveMatchesDaysAndCutoff() {
        let profile = CoupleProfile()
        let acctId = UUID()
        let dec = MonthKey(year: 2026, month: 12)
        let ref = DateHelpers.date(year: 2026, month: 12, day: 10)
        let txs = [
            Transaction(date: DateHelpers.date(year: 2026, month: 12, day: 2), merchant: "Food", amount: 100, categoryId: DefaultCategories.groceriesId, accountId: acctId, paidBy: .partnerA, split: .even),
            Transaction(date: DateHelpers.date(year: 2026, month: 12, day: 8), merchant: "Dinner", amount: 50, categoryId: DefaultCategories.diningId, accountId: acctId, paidBy: .partnerB, split: .even)
        ]

        let series = FinanceAnalyticsEngine.spendingPaceSeries(
            for: dec,
            totalBudget: 3100,
            transactions: txs,
            categories: DefaultCategories.all,
            lens: .ours,
            profile: profile,
            referenceDate: ref
        )

        XCTAssertEqual(series.count, 31)
        XCTAssertEqual(series[1].actualCumulative, 100) // Day 2
        XCTAssertEqual(series[9].actualCumulative, 150) // Day 10
        XCTAssertEqual(series[10].actualCumulative, nil)
        XCTAssertEqual(series[30].idealCumulative, 3100)
    }

    func testRolloverDoesNotInflateBrandNewHouseholdWithNoPriorHistory() {
        let profile = CoupleProfile()
        let dec2026 = MonthKey(year: 2026, month: 12)
        let refDate = DateHelpers.date(year: 2026, month: 12, day: 15)

        let budgets = [
            BudgetItem(categoryId: DefaultCategories.rentId, monthlyLimit: 2400, rolloverEnabled: false),
            BudgetItem(categoryId: DefaultCategories.groceriesId, monthlyLimit: 600, rolloverEnabled: true),
            BudgetItem(categoryId: DefaultCategories.dateNightId, monthlyLimit: 250, rolloverEnabled: true)
        ]

        // Brand-new household with zero transactions -> must NOT fabricate +$850 phantom rollover.
        let overview = BudgetEngine.evaluateBudgets(
            for: dec2026,
            budgets: budgets,
            categories: DefaultCategories.all,
            transactions: [],
            lens: .ours,
            profile: profile,
            referenceDate: refDate
        )

        XCTAssertEqual(overview.totalEffectiveBudget, 3250)
        for item in overview.items {
            XCTAssertEqual(item.rolloverAmount, 0)
            XCTAssertEqual(item.effectiveLimit, item.baseLimit)
        }
    }

    func testSuggestedBudgetAllocationsMatchExactMonthlyTotal() {
        for target in [Decimal(1250), Decimal(3000), Decimal(4500), Decimal(5370), Decimal(6000), Decimal(8000)] {
            let budgets = BudgetEngine.makeSuggestedBudgets(forTotal: target, categories: DefaultCategories.all)
            let sum = budgets.reduce(Decimal(0)) { $0 + $1.monthlyLimit }
            XCTAssertEqual(sum, target, "Suggested allocation sum should match \(target) exactly")
            XCTAssertFalse(budgets.isEmpty)
        }
        XCTAssertTrue(BudgetEngine.makeSuggestedBudgets(forTotal: 0).isEmpty)
    }

    func testReplaceBudgetsTombstonesRemovedItemsWithoutDeletingCategoriesAcrossSync() {
        let phone1 = DuetStore(data: DemoDataFactory.makeDemoWorkspace())
        let phone2 = DuetStore(data: phone1.data)

        // Phone 1 replaces budgets with just Rent ($2,800) and Groceries ($500)
        let customBudgets = [
            BudgetItem(categoryId: DefaultCategories.rentId, monthlyLimit: 2800),
            BudgetItem(categoryId: DefaultCategories.groceriesId, monthlyLimit: 500)
        ]
        phone1.replaceBudgets(customBudgets)

        // Simulate Phone 2 syncing Phone 1's update
        let merged = WorkspaceMerger.merge(local: phone2.data, remote: phone1.data)
        XCTAssertEqual(merged.budgets.count, 2)
        let total = merged.budgets.reduce(Decimal(0)) { $0 + $1.monthlyLimit }
        XCTAssertEqual(total, 3300)
        // Underlying categories (like Dining Out, Shopping) must NOT be deleted when their budgets are removed
        XCTAssertTrue(merged.categories.contains(where: { $0.id == DefaultCategories.diningId }))
        XCTAssertTrue(merged.categories.contains(where: { $0.id == DefaultCategories.shoppingId }))
    }
}
