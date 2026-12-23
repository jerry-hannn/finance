import XCTest
@testable import DuetCore

final class RulesAndRecurringTests: XCTestCase {

    func testRulesEngineAppliesCategoryRenameSplitAndTags() {
        let rule = TransactionRule(
            name: "TJ Rule",
            merchantPattern: "trader joe",
            matchType: .contains,
            assignCategoryId: DefaultCategories.groceriesId,
            assignSplitMode: .even,
            renameMerchantTo: "Trader Joe's",
            addTags: ["groceries", "shared"],
            autoMarkReviewed: true
        )

        let rawTx = Transaction(
            merchant: "TRADER JOE'S #142 NYC",
            amount: 88.50,
            categoryId: DefaultCategories.diningId,
            accountId: UUID(),
            paidBy: .partnerA,
            split: .personal,
            isReviewed: false
        )

        let applied = RulesEngine.apply(rules: [rule], to: rawTx)
        XCTAssertEqual(applied.merchant, "Trader Joe's")
        XCTAssertEqual(applied.categoryId, DefaultCategories.groceriesId)
        XCTAssertEqual(applied.split.mode, .even)
        XCTAssertEqual(applied.tags, ["groceries", "shared"])
        XCTAssertTrue(applied.isReviewed)
    }

    func testRecurringPaymentAdvancesDateAndCreatesSplitTransaction() {
        let acctId = UUID()
        let dueDate = DateHelpers.date(year: 2026, month: 12, day: 1)
        let rent = RecurringItem(
            name: "Apartment Rent",
            iconName: "house.fill",
            amount: 2600,
            frequency: .monthly,
            nextDueDate: dueDate,
            categoryId: DefaultCategories.rentId,
            accountId: acctId,
            paidBy: .partnerA,
            split: .fair,
            isSubscription: false
        )

        let (tx, updated) = RecurringEngine.logPayment(for: rent, paidDate: dueDate)
        XCTAssertEqual(tx.merchant, "Apartment Rent")
        XCTAssertEqual(tx.amount, 2600)
        XCTAssertEqual(tx.split.mode, .incomeProportional)
        XCTAssertTrue(tx.isRecurring)
        XCTAssertEqual(MonthKey(date: updated.nextDueDate), MonthKey(year: 2027, month: 1))
    }

    func testInvestmentEngineComputesGainAndAssetAllocation() {
        let acctId = UUID()
        let acct = Account(id: acctId, name: "Brokerage", institution: "Fidelity", type: .investment, ownership: .joint, balance: 15000)
        let holdings = [
            InvestmentHolding(accountId: acctId, symbol: "VOO", name: "S&P 500", assetClass: .usEquity, shares: 20, averageCostBasis: 400, currentPrice: 500),
            InvestmentHolding(accountId: acctId, symbol: "BTC", name: "Bitcoin", assetClass: .crypto, shares: Decimal(string: "0.05")!, averageCostBasis: 80000, currentPrice: 100000)
        ]

        let summary = InvestmentEngine.portfolioSummary(holdings: holdings, accounts: [acct], lens: .ours)
        XCTAssertEqual(summary.totalValue, 15000)
        XCTAssertEqual(summary.totalCostBasis, 12000)
        XCTAssertEqual(summary.unrealizedGain, 3000)
        XCTAssertEqual(summary.unrealizedReturnPercent, 25.0, accuracy: 0.01)
        XCTAssertEqual(summary.allocations.count, 2)
        XCTAssertEqual(summary.allocations[0].assetClass, .usEquity)
    }
}
