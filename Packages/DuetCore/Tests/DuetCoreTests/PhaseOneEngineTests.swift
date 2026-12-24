import XCTest
@testable import DuetCore

final class PhaseOneEngineTests: XCTestCase {

    func testFidelityCMACoreSweepNoiseIsFilteredOut() {
        let store = DuetStore(data: DuetWorkspaceData(accounts: [
            Account(name: "Jerry Fidelity CMA", institution: "Fidelity", type: .checking, ownership: .partnerA, balance: 12000)
        ]))
        let acctId = store.data.accounts[0].id

        let csv = """
        Date,Merchant,Amount,Type,Category
        2026-12-10,REDEMPTION FROM CORE ACCOUNT SPAXX,1450.00,Expense,
        2026-12-10,YOU BOUGHT FIDELITY GOVERNMENT MONEY MARKET (SPAXX),-500.00,Expense,
        2026-12-11,CHASE CREDIT CRD AUTOPAY,-1450.00,Expense,
        2026-12-12,Trader Joe's,-88.40,Expense,Groceries
        """

        let rows = CSVService.parseTransactions(from: csv)
        let report = store.importCSVRows(rows, accountId: acctId, paidBy: .partnerA, defaultSplitMode: .personal)

        XCTAssertEqual(report.ignoredNoiseCount, 2)
        XCTAssertEqual(report.autoTransferCount, 1)
        XCTAssertEqual(report.addedCount, 2)

        let chasePayment = store.data.transactions.first { $0.merchant.contains("CHASE") }
        XCTAssertEqual(chasePayment?.kind, .transfer)
        XCTAssertEqual(chasePayment?.categoryId, DefaultCategories.creditCardPaymentId)
        XCTAssertEqual(chasePayment?.isReviewed, true)

        let tj = store.data.transactions.first { $0.merchant == "Trader Joe's" }
        XCTAssertEqual(tj?.kind, .expense)
        XCTAssertEqual(tj?.categoryId, DefaultCategories.groceriesId)
    }

    func testApplePayTapMatchesCardInferCategoryAndDeduplicatesPostedCharge() {
        let bilt = Account(name: "Bilt Mastercard", institution: "Bilt", type: .creditCard, ownership: .partnerA, balance: 400)
        let amex = Account(name: "Amex Gold", institution: "American Express", type: .creditCard, ownership: .partnerB, balance: 200)
        let store = DuetStore(data: DuetWorkspaceData(accounts: [bilt, amex]))

        let tapDate = DateHelpers.date(year: 2026, month: 12, day: 18)
        let tapDecision = store.ingestApplePayTap(
            amount: Decimal(string: "34.50")!,
            merchant: "Sweetgreen",
            cardName: "Bilt Mastercard",
            date: tapDate,
            paidBy: .partnerA
        )

        guard case .accepted(let logged) = tapDecision else {
            return XCTFail("Expected Apple Pay tap to be accepted")
        }
        XCTAssertEqual(logged.accountId, bilt.id)
        XCTAssertEqual(logged.categoryId, DefaultCategories.diningId)
        XCTAssertFalse(logged.isReviewed, "Apple Pay taps should land unsorted in the Swipe-to-Sort deck")

        // User swipes left (50/50)
        store.quickUpdateSplit(transactionId: logged.id, mode: .even)
        XCTAssertEqual(store.data.transactions.first?.split.mode, .even)

        // Two days later, the posted charge arrives via CSV/Plaid -> should deduplicate & preserve 50/50!
        let postedRow = CSVParsedRow(
            date: DateHelpers.date(year: 2026, month: 12, day: 20),
            merchant: "SWEETGREEN #104",
            amount: Decimal(string: "34.50")!,
            kind: .expense
        )
        let batch = store.importCSVRows([postedRow], accountId: bilt.id, paidBy: .partnerA, defaultSplitMode: .personal)
        XCTAssertEqual(batch.deduplicatedCount, 1)
        XCTAssertEqual(batch.addedCount, 0)
        XCTAssertEqual(store.data.transactions.count, 1)
        XCTAssertEqual(store.data.transactions[0].split.mode, .even)
    }

    func testVenmoAndMessagesDeepLinkBuilder() {
        let payURL = PaymentLinkBuilder.venmoURL(
            action: .pay,
            recipientHandle: "@alyssa-m",
            amount: Decimal(string: "142.5")!,
            note: "Duet settle-up"
        )
        XCTAssertNotNil(payURL)
        XCTAssertEqual(payURL?.scheme, "venmo")
        XCTAssertEqual(payURL?.host, "paycharge")
        let query = payURL?.absoluteString ?? ""
        XCTAssertTrue(query.contains("txn=pay"))
        XCTAssertTrue(query.contains("recipients=alyssa-m"))
        XCTAssertTrue(query.contains("amount=142.50"))

        let smsURL = PaymentLinkBuilder.messagesURL(body: "Settling up $142.50")
        XCTAssertEqual(smsURL?.scheme, "sms")
    }

    func testWorkspaceMergerPreservesConcurrentTwoPhoneEditsAndTombstones() {
        let acct = Account(name: "Chase Sapphire", institution: "Chase", type: .creditCard, ownership: .partnerA, balance: 500)
        let sharedTx = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 10),
            merchant: "Trader Joe's",
            amount: 80,
            categoryId: DefaultCategories.groceriesId,
            accountId: acct.id,
            paidBy: .partnerA,
            split: .personal,
            isReviewed: false,
            updatedAt: DateHelpers.date(year: 2026, month: 12, day: 10)
        )
        let deletedTx = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 9),
            merchant: "Accidental Duplicate",
            amount: 12,
            categoryId: DefaultCategories.coffeeId,
            accountId: acct.id,
            paidBy: .partnerA
        )

        var phoneA = DuetWorkspaceData(
            lastModifiedAt: DateHelpers.date(year: 2026, month: 12, day: 18),
            profile: CoupleProfile(activeUserRole: .partnerA),
            accounts: [acct],
            transactions: [sharedTx, deletedTx]
        )
        var phoneB = phoneA
        phoneB.profile.activeUserRole = .partnerB

        // Phone A deletes `deletedTx` and adds a new lunch
        let phoneANewTx = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 19),
            merchant: "Cava",
            amount: 18,
            categoryId: DefaultCategories.diningId,
            accountId: acct.id,
            paidBy: .partnerA
        )
        phoneA.transactions.removeAll { $0.id == deletedTx.id }
        phoneA.deletedRecordIds.insert(deletedTx.id)
        phoneA.transactions.append(phoneANewTx)

        // Concurrently on Phone B, partner B swipes `sharedTx` to 50/50 and logs a coffee
        var swiped = sharedTx
        swiped.split = .even
        swiped.isReviewed = true
        swiped.updatedAt = DateHelpers.date(year: 2026, month: 12, day: 19)
        let phoneBNewTx = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 19),
            merchant: "Blue Bottle",
            amount: 7.50,
            categoryId: DefaultCategories.coffeeId,
            accountId: acct.id,
            paidBy: .partnerB
        )
        phoneB.transactions = [swiped, deletedTx, phoneBNewTx]
        phoneB.lastModifiedAt = DateHelpers.date(year: 2026, month: 12, day: 19)

        let mergedOnPhoneA = WorkspaceMerger.merge(local: phoneA, remote: phoneB)

        // Keeps Phone A's local activeUserRole
        XCTAssertEqual(mergedOnPhoneA.profile.activeUserRole, .partnerA)
        // Honors deletion tombstone
        XCTAssertFalse(mergedOnPhoneA.transactions.contains { $0.id == deletedTx.id })
        // Preserves BOTH newly added expenses
        XCTAssertTrue(mergedOnPhoneA.transactions.contains { $0.id == phoneANewTx.id })
        XCTAssertTrue(mergedOnPhoneA.transactions.contains { $0.id == phoneBNewTx.id })
        // Picks up Phone B's newer swipe decision on sharedTx
        let mergedShared = mergedOnPhoneA.transactions.first { $0.id == sharedTx.id }
        XCTAssertEqual(mergedShared?.split.mode, .even)
        XCTAssertEqual(mergedShared?.isReviewed, true)
    }
}
