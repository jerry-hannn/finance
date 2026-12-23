import XCTest
@testable import DuetCore

final class SplitEngineTests: XCTestCase {

    private var profile: CoupleProfile!
    private let accountId = UUID()

    override func setUp() {
        super.setUp()
        // 60% Alex ($6,000), 40% Maya ($4,000) for crisp proportional math tests.
        profile = CoupleProfile(
            householdName: "Alex & Maya",
            partnerA: Partner(role: .partnerA, name: "Alex", initials: "A", accentHex: "#34D399", monthlyNetIncome: 6000),
            partnerB: Partner(role: .partnerB, name: "Maya", initials: "M", accentHex: "#A78BFA", monthlyNetIncome: 4000)
        )
    }

    func testEvenSplitHandlesOddCentsWithoutLosingAPenny() {
        let tx = Transaction(
            merchant: "Coffee",
            amount: Decimal(string: "10.01")!,
            categoryId: DefaultCategories.coffeeId,
            accountId: accountId,
            paidBy: .partnerA,
            split: .even
        )
        let result = SplitEngine.computeSplit(for: tx, profile: profile)
        XCTAssertEqual(result.partnerAShare + result.partnerBShare, Decimal(string: "10.01")!)
        XCTAssertEqual(result.partnerAShare, Decimal(string: "5.01")!)
        XCTAssertEqual(result.partnerBShare, Decimal(string: "5.00")!)
        XCTAssertEqual(result.netImpactToPartnerA, Decimal(string: "5.00")!)
        XCTAssertEqual(result.debtor, .partnerB)
    }

    func testIncomeProportionalFairSplit() {
        let rent = Transaction(
            merchant: "Rent",
            amount: 3000,
            categoryId: DefaultCategories.rentId,
            accountId: accountId,
            paidBy: .partnerA,
            split: .fair
        )
        let result = SplitEngine.computeSplit(for: rent, profile: profile)
        XCTAssertEqual(result.partnerAShare, 1800)
        XCTAssertEqual(result.partnerBShare, 1200)
        XCTAssertEqual(result.netImpactToPartnerA, 1200)
    }

    func testCustomPercentageSplitPaidByPartnerB() {
        let dinner = Transaction(
            merchant: "Sushi",
            amount: 100,
            categoryId: DefaultCategories.diningId,
            accountId: accountId,
            paidBy: .partnerB,
            split: SplitConfiguration(mode: .customPercentage, partnerAPercentage: 70)
        )
        let result = SplitEngine.computeSplit(for: dinner, profile: profile)
        XCTAssertEqual(result.partnerAShare, 70)
        XCTAssertEqual(result.partnerBShare, 30)
        // Maya paid $100, Alex's share is $70 -> Alex owes Maya $70 (negative netImpactToPartnerA)
        XCTAssertEqual(result.netImpactToPartnerA, -70)
        XCTAssertEqual(result.debtor, .partnerA)
    }

    func testExactAmountsSplit() {
        let target = Transaction(
            merchant: "Target",
            amount: 120,
            categoryId: DefaultCategories.shoppingId,
            accountId: accountId,
            paidBy: .partnerA,
            split: SplitConfiguration(mode: .exactAmounts, partnerAExactAmount: 35, partnerBExactAmount: 85)
        )
        let result = SplitEngine.computeSplit(for: target, profile: profile)
        XCTAssertEqual(result.partnerAShare, 35)
        XCTAssertEqual(result.partnerBShare, 85)
        XCTAssertEqual(result.netImpactToPartnerA, 85)
    }

    func testItemizedReceiptProratesTaxAndTipProportionally() {
        // Subtotal: Alex gets $60 personal + $20 (half of $40 shared) = $80 (80%)
        // Maya gets $0 personal + $20 (half of $40 shared) = $20 (20%)
        // Tax = $10 -> Alex $8, Maya $2
        // Tip = $20 -> Alex $16, Maya $4
        // Total = $130 -> Alex $104, Maya $26
        let items = [
            ReceiptLineItem(name: "Alex Steak", amount: 60, assignment: .partnerA),
            ReceiptLineItem(name: "Shared Appetizers", amount: 40, assignment: .sharedEven)
        ]
        let total = SplitEngine.receiptTotal(lineItems: items, tax: 10, tip: 20)
        XCTAssertEqual(total, 130)

        let tx = Transaction(
            merchant: "Steakhouse",
            amount: total,
            categoryId: DefaultCategories.dateNightId,
            accountId: accountId,
            paidBy: .partnerB,
            split: SplitConfiguration(mode: .itemizedReceipt, lineItems: items, receiptTax: 10, receiptTip: 20)
        )

        let result = SplitEngine.computeSplit(for: tx, profile: profile)
        XCTAssertEqual(result.taxPartnerA, 8)
        XCTAssertEqual(result.taxPartnerB, 2)
        XCTAssertEqual(result.tipPartnerA, 16)
        XCTAssertEqual(result.tipPartnerB, 4)
        XCTAssertEqual(result.partnerAShare, 104)
        XCTAssertEqual(result.partnerBShare, 26)
        XCTAssertEqual(result.netImpactToPartnerA, -104)
    }

    func testTreatModeCreatesZeroDebtAndCountsAsPayerCost() {
        let treat = Transaction(
            merchant: "Osteria",
            amount: 150,
            categoryId: DefaultCategories.dateNightId,
            accountId: accountId,
            paidBy: .partnerA,
            split: .treat
        )
        let result = SplitEngine.computeSplit(for: treat, profile: profile)
        XCTAssertEqual(result.partnerAShare, 150)
        XCTAssertEqual(result.partnerBShare, 0)
        XCTAssertEqual(result.netImpactToPartnerA, 0)
        XCTAssertNil(result.debtor)
    }

    func testPaidForPartnerModeIsFullIOU() {
        let iou = Transaction(
            merchant: "Sephora",
            amount: 80,
            categoryId: DefaultCategories.shoppingId,
            accountId: accountId,
            paidBy: .partnerA,
            split: .paidForPartner
        )
        let result = SplitEngine.computeSplit(for: iou, profile: profile)
        XCTAssertEqual(result.partnerAShare, 0)
        XCTAssertEqual(result.partnerBShare, 80)
        XCTAssertEqual(result.netImpactToPartnerA, 80)
    }

    func testBalanceSummaryReconcilesMultipleExpensesAndSettlements() {
        // 1. Alex pays $200 shared 50/50 -> Maya owes Alex $100
        // 2. Maya pays $60 shared 50/50 -> Alex owes Maya $30 (net: Maya owes Alex $70)
        // 3. Alex treats $50 -> net stays $70, treatCountPartnerA = 1
        // 4. Maya settles $70 via Venmo -> All Square!
        let t1 = Transaction(merchant: "Groceries", amount: 200, categoryId: DefaultCategories.groceriesId, accountId: accountId, paidBy: .partnerA, split: .even)
        let t2 = Transaction(merchant: "Dinner", amount: 60, categoryId: DefaultCategories.diningId, accountId: accountId, paidBy: .partnerB, split: .even)
        let t3 = Transaction(merchant: "Coffee", amount: 50, categoryId: DefaultCategories.coffeeId, accountId: accountId, paidBy: .partnerA, split: .treat)

        let beforeSettle = SplitEngine.computeBalanceSummary(transactions: [t1, t2, t3], settlements: [], profile: profile)
        XCTAssertEqual(beforeSettle.netOwedToPartnerA, 70)
        XCTAssertEqual(beforeSettle.debtor, .partnerB)
        XCTAssertEqual(beforeSettle.creditor, .partnerA)
        XCTAssertEqual(beforeSettle.treatCountPartnerA, 1)
        XCTAssertFalse(beforeSettle.isAllSquare)

        let settlement = Settlement(fromPartner: .partnerB, toPartner: .partnerA, amount: 70, method: .venmo)
        let afterSettle = SplitEngine.computeBalanceSummary(transactions: [t1, t2, t3], settlements: [settlement], profile: profile)
        XCTAssertTrue(afterSettle.isAllSquare)
        XCTAssertEqual(afterSettle.amountOwed, 0)
        XCTAssertNil(afterSettle.debtor)
    }

    func testFairSplitFallsBackTo5050WhenCombinedIncomeIsZero() {
        let zeroProfile = CoupleProfile(
            partnerA: Partner(role: .partnerA, name: "A", initials: "A", accentHex: "#34D399", monthlyNetIncome: 0),
            partnerB: Partner(role: .partnerB, name: "B", initials: "B", accentHex: "#A78BFA", monthlyNetIncome: 0)
        )
        let tx = Transaction(merchant: "Utilities", amount: 100, categoryId: DefaultCategories.utilitiesId, accountId: accountId, paidBy: .partnerA, split: .fair)
        let result = SplitEngine.computeSplit(for: tx, profile: zeroProfile)
        XCTAssertEqual(result.partnerAShare, 50)
        XCTAssertEqual(result.partnerBShare, 50)
    }

    func testItemizedReceiptSupportsSharedFairLineItems() {
        let items = [
            ReceiptLineItem(name: "Household Pantry", amount: 100, assignment: .sharedFair)
        ]
        let tx = Transaction(
            merchant: "Costco",
            amount: 100,
            categoryId: DefaultCategories.groceriesId,
            accountId: accountId,
            paidBy: .partnerA,
            split: SplitConfiguration(mode: .itemizedReceipt, lineItems: items, receiptTax: 0, receiptTip: 0)
        )
        let result = SplitEngine.computeSplit(for: tx, profile: profile)
        XCTAssertEqual(result.partnerAShare, 60)
        XCTAssertEqual(result.partnerBShare, 40)
        XCTAssertEqual(result.netImpactToPartnerA, 40)
    }
}
