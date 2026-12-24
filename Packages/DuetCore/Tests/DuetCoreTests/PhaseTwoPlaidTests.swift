import XCTest
@testable import DuetCore

final class PhaseTwoPlaidTests: XCTestCase {

    func testLegacyTransactionJSONDecodesWithoutNewPlaidFields() throws {
        let txId = UUID()
        let catId = DefaultCategories.groceriesId
        let acctId = UUID()
        let legacyJSON = """
        {
          "id": "\(txId.uuidString)",
          "date": "2026-12-10T12:00:00Z",
          "merchant": "Trader Joe's",
          "amount": 54.25,
          "kind": "expense",
          "categoryId": "\(catId.uuidString)",
          "accountId": "\(acctId.uuidString)",
          "paidBy": "partnerA",
          "split": {
            "mode": "even",
            "partnerAPercentage": 50,
            "partnerAExactAmount": 0,
            "partnerBExactAmount": 0,
            "lineItems": [],
            "receiptTax": 0,
            "receiptTip": 0,
            "isSettled": false
          },
          "isReviewed": true,
          "isRecurring": false,
          "tags": [],
          "notes": "",
          "reactions": []
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(Transaction.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.id, txId)
        XCTAssertEqual(decoded.isPending, false)
        XCTAssertNil(decoded.externalId)
        XCTAssertNil(decoded.pendingExternalId)
    }

    func testPlaidFeedReconcilesPendingToPostedWhilePreservingSwipeDecision() throws {
        let profile = CoupleProfile(
            householdName: "Jerry & Alyssa",
            partnerA: Partner(role: .partnerA, name: "Jerry", initials: "J", accentHex: "#34D399", monthlyNetIncome: 6000, venmoHandle: "jerry-h"),
            partnerB: Partner(role: .partnerB, name: "Alyssa", initials: "A", accentHex: "#A78BFA", monthlyNetIncome: 5000, venmoHandle: "alyssa-m")
        )
        let store = DuetStore(data: DuetWorkspaceData(profile: profile, accounts: [], categories: DefaultCategories.all))

        // Step 1: Initial Plaid feed with Fidelity CMA + Chase Sapphire, SPAXX noise, CC autopay, and a pending Trader Joe's charge
        let initialFeed = PlaidFeedPayload(
            items: [],
            usedTrialSlots: 2,
            maxTrialSlots: 10,
            accounts: [
                PlaidSyncedAccount(
                    accountId: "plaid_chase_1",
                    itemId: "item_chase",
                    partnerRole: .partnerA,
                    institutionName: "Chase",
                    name: "Sapphire Preferred",
                    officialName: nil,
                    mask: "4821",
                    type: "credit",
                    subtype: "credit card",
                    currentBalance: 640.00,
                    availableBalance: 14360.00,
                    creditLimit: 15000.00,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-21T10:00:00Z"
                ),
                PlaidSyncedAccount(
                    accountId: "plaid_fid_1",
                    itemId: "item_fid",
                    partnerRole: .partnerA,
                    institutionName: "Fidelity",
                    name: "Cash Management",
                    officialName: nil,
                    mask: "9012",
                    type: "depository",
                    subtype: "checking",
                    currentBalance: 8200.00,
                    availableBalance: 8200.00,
                    creditLimit: nil,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-21T10:00:00Z"
                )
            ],
            transactions: [
                PlaidSyncedTransaction(
                    transactionId: "tx_spaxx_1",
                    itemId: "item_fid",
                    accountId: "plaid_fid_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-21",
                    name: "REDEMPTION FROM CORE ACCOUNT SPAXX",
                    merchantName: nil,
                    amount: 1200.00,
                    pending: false,
                    categoryPrimary: "TRANSFER_OUT",
                    categoryDetailed: nil
                ),
                PlaidSyncedTransaction(
                    transactionId: "tx_autopay_1",
                    itemId: "item_fid",
                    accountId: "plaid_fid_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-21",
                    name: "CHASE CREDIT CRD AUTOPAY",
                    merchantName: "Chase Credit Card",
                    amount: 1200.00,
                    pending: false,
                    categoryPrimary: "LOAN_PAYMENTS",
                    categoryDetailed: nil
                ),
                PlaidSyncedTransaction(
                    transactionId: "tx_pending_tj",
                    itemId: "item_chase",
                    accountId: "plaid_chase_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-21",
                    name: "TRADER JOES #104",
                    merchantName: "Trader Joe's",
                    amount: 72.50,
                    pending: true,
                    categoryPrimary: "FOOD_AND_DRINK",
                    categoryDetailed: "FOOD_AND_DRINK_GROCERIES"
                ),
                PlaidSyncedTransaction(
                    transactionId: "tx_canceled_hold",
                    itemId: "item_chase",
                    accountId: "plaid_chase_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-21",
                    name: "HOTEL AUTH HOLD",
                    merchantName: "Marriott",
                    amount: 200.00,
                    pending: true,
                    categoryPrimary: "TRAVEL",
                    categoryDetailed: nil
                )
            ],
            removedTransactionIds: []
        )

        let r1 = store.ingestPlaidFeed(initialFeed)
        XCTAssertEqual(store.data.accounts.count, 2)
        XCTAssertEqual(r1.ignoredNoiseCount, 1)
        XCTAssertEqual(r1.autoTransferCount, 1)
        XCTAssertEqual(r1.addedCount, 3)

        // Jerry swipes the pending Trader Joe's charge LEFT -> 50/50 split!
        guard let pendingTJ = store.data.transactions.first(where: { $0.externalId == "tx_pending_tj" }) else {
            return XCTFail("Missing pending Trader Joe's tx")
        }
        XCTAssertTrue(pendingTJ.isPending)
        XCTAssertEqual(pendingTJ.categoryId, DefaultCategories.groceriesId)
        store.quickUpdateSplit(transactionId: pendingTJ.id, mode: .even)

        // Step 2: Posted feed replaces tx_pending_tj with tx_posted_tj (final amount $74.00) and cancels tx_canceled_hold
        let postedFeed = PlaidFeedPayload(
            items: [],
            usedTrialSlots: 2,
            maxTrialSlots: 10,
            accounts: [
                PlaidSyncedAccount(
                    accountId: "plaid_chase_1",
                    itemId: "item_chase",
                    partnerRole: .partnerA,
                    institutionName: "Chase",
                    name: "Sapphire Preferred",
                    officialName: nil,
                    mask: "4821",
                    type: "credit",
                    subtype: "credit card",
                    currentBalance: 714.00,
                    availableBalance: 14286.00,
                    creditLimit: 15000.00,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-22T10:00:00Z"
                )
            ],
            transactions: [
                PlaidSyncedTransaction(
                    transactionId: "tx_posted_tj",
                    itemId: "item_chase",
                    accountId: "plaid_chase_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: "tx_pending_tj",
                    date: "2026-12-22",
                    name: "TRADER JOES #104",
                    merchantName: "Trader Joe's",
                    amount: 74.00,
                    pending: false,
                    categoryPrimary: "FOOD_AND_DRINK",
                    categoryDetailed: "FOOD_AND_DRINK_GROCERIES"
                )
            ],
            removedTransactionIds: ["tx_pending_tj", "tx_canceled_hold"]
        )

        let r2 = store.ingestPlaidFeed(postedFeed)
        XCTAssertEqual(r2.updatedPendingCount, 1)
        XCTAssertEqual(r2.removedCount, 1) // Only tx_canceled_hold removed; tx_pending_tj was upgraded in place!
        XCTAssertEqual(store.data.accounts.count, 2) // Upserted, not duplicated
        XCTAssertEqual(store.data.accounts.first(where: { $0.externalProviderId == "plaid_chase_1" })?.balance, 714)

        let upgraded = try XCTUnwrap(store.data.transactions.first(where: { $0.id == pendingTJ.id }))
        XCTAssertEqual(upgraded.externalId, "tx_posted_tj")
        XCTAssertEqual(upgraded.isPending, false)
        XCTAssertEqual(upgraded.amount, 74)
        XCTAssertEqual(upgraded.split.mode, .even, "Swipe 50/50 split MUST survive pending -> posted reconciliation")
        XCTAssertEqual(upgraded.isReviewed, true)
        XCTAssertNil(store.data.transactions.first(where: { $0.externalId == "tx_canceled_hold" }))
    }

    func testPartnerSettlementHintDetectsVenmoTransferToPartner() throws {
        let profile = CoupleProfile(
            householdName: "Jerry & Alyssa",
            partnerA: Partner(role: .partnerA, name: "Jerry", initials: "J", accentHex: "#34D399", monthlyNetIncome: 6000, venmoHandle: "jerry-h"),
            partnerB: Partner(role: .partnerB, name: "Alyssa", initials: "A", accentHex: "#A78BFA", monthlyNetIncome: 5000, venmoHandle: "alyssa-m")
        )
        let hint = try XCTUnwrap(TransactionIngestionEngine.detectPotentialPartnerSettlement(
            transactionId: UUID(),
            merchant: "VENMO PAYMENT ALYSSA",
            amount: 215.50,
            date: Date(),
            paidBy: .partnerA,
            profile: profile
        ))
        XCTAssertEqual(hint.fromPartner, .partnerA)
        XCTAssertEqual(hint.toPartner, .partnerB)
        XCTAssertEqual(hint.suggestedMethod, .venmo)
        XCTAssertEqual(hint.amount, 215.50)
    }

    func testJoinAdoptsRemoteWorkspaceWithoutDoublingDemoDataAndPreservesLocalRole() {
        let phone1 = DuetStore(data: DemoDataFactory.makeDemoWorkspace())
        var phone2Initial = DemoDataFactory.makeDemoWorkspace()
        phone2Initial.profile.activeUserRole = .partnerB
        let phone2 = DuetStore(data: phone2Initial)

        // Joining adopts Phone 1's exact household rather than unioning two independent demo sets
        phone2.replaceWithRemoteWorkspace(phone1.data)

        XCTAssertEqual(phone2.data.transactions.count, phone1.data.transactions.count)
        XCTAssertEqual(phone2.data.accounts.count, phone1.data.accounts.count)
        XCTAssertEqual(phone2.data.profile.activeUserRole, .partnerB)
    }

    func testStartFreshBlankHouseholdTombstonesPriorRecordsAcrossSyncedPhones() {
        let phone1 = DuetStore(data: DemoDataFactory.makeDemoWorkspace())
        let staleRemoteSnapshot = phone1.data
        XCTAssertGreaterThan(staleRemoteSnapshot.transactions.count, 5)

        phone1.startFreshBlankHousehold(profile: phone1.data.profile)
        XCTAssertEqual(phone1.data.transactions.count, 0)

        // Merging with an older remote snapshot containing demo records must NOT resurrect them
        phone1.mergeRemoteWorkspace(staleRemoteSnapshot)
        XCTAssertEqual(phone1.data.transactions.count, 0)
        XCTAssertEqual(phone1.data.accounts.count, 0)
    }

    func testSoloPrivacyMasksOnlyOtherPartnersSoloExpensesAcrossUIExportAndMoneyDate() {
        var profile = CoupleProfile(
            householdName: "Jerry & Alyssa",
            partnerA: Partner(role: .partnerA, name: "Jerry", initials: "J", accentHex: "#34D399", monthlyNetIncome: 6000),
            partnerB: Partner(role: .partnerB, name: "Alyssa", initials: "A", accentHex: "#A78BFA", monthlyNetIncome: 5000),
            activeUserRole: .partnerA,
            hidePartnerASoloDetails: false,
            hidePartnerBSoloDetails: true
        )

        let acctId = UUID()
        let refDate = Date()
        let alyssaSoloGift = Transaction(
            date: refDate,
            merchant: "Tiffany & Co Surprise",
            amount: 450,
            kind: .expense,
            categoryId: DefaultCategories.shoppingId,
            accountId: acctId,
            paidBy: .partnerB,
            split: .personal,
            notes: "Jerry's birthday gift"
        )
        let alyssaSharedDinner = Transaction(
            date: refDate,
            merchant: "Osteria Mozza",
            amount: 180,
            kind: .expense,
            categoryId: DefaultCategories.diningId,
            accountId: acctId,
            paidBy: .partnerB,
            split: .even
        )
        let jerrySolo = Transaction(
            date: refDate,
            merchant: "Golf Range",
            amount: 60,
            kind: .expense,
            categoryId: DefaultCategories.wellnessId,
            accountId: acctId,
            paidBy: .partnerA,
            split: .personal
        )

        // On Jerry's phone (partnerA): Alyssa's Solo is masked, Alyssa's Shared is visible, Jerry's own Solo is visible
        XCTAssertTrue(profile.isTransactionMaskedForActiveViewer(alyssaSoloGift))
        XCTAssertEqual(profile.displayMerchant(for: alyssaSoloGift), "Private Solo Expense")
        XCTAssertEqual(profile.displayNotes(for: alyssaSoloGift), "")
        XCTAssertFalse(profile.isTransactionMaskedForActiveViewer(alyssaSharedDinner))
        XCTAssertFalse(profile.isTransactionMaskedForActiveViewer(jerrySolo))

        // CSV export on Jerry's phone must NOT leak Tiffany or notes
        let csv = CSVService.exportTransactions(
            [alyssaSoloGift, alyssaSharedDinner],
            categories: DefaultCategories.all,
            accounts: [Account(id: acctId, name: "Alyssa Amex", institution: "Amex", type: .creditCard, ownership: .partnerB, balance: 630)],
            profile: profile
        )
        XCTAssertTrue(csv.contains("Private Solo Expense"))
        XCTAssertFalse(csv.contains("Tiffany"))
        XCTAssertFalse(csv.contains("birthday gift"))
        XCTAssertTrue(csv.contains("Osteria Mozza"))

        // MoneyDate biggestSplurge must NOT leak Alyssa's private $450 gift to Jerry
        let report = MoneyDateEngine.generateReport(
            for: MonthKey(date: refDate),
            profile: profile,
            accounts: [],
            transactions: [alyssaSoloGift, alyssaSharedDinner],
            settlements: [],
            categories: DefaultCategories.all,
            budgets: [],
            recurring: [],
            goals: [],
            referenceDate: refDate
        )
        XCTAssertEqual(report.biggestSplurge?.merchant, "Osteria Mozza")

        // On Alyssa's phone (partnerB): she sees her own Solo gift in full!
        profile.activeUserRole = .partnerB
        XCTAssertFalse(profile.isTransactionMaskedForActiveViewer(alyssaSoloGift))
        XCTAssertEqual(profile.displayMerchant(for: alyssaSoloGift), "Tiffany & Co Surprise")
    }

    func testWorkspaceMergerKeepsEachPhoneAuthoritativeForOwnSoloPrivacyFlag() {
        let now = Date()
        var phoneAProfile = CoupleProfile(activeUserRole: .partnerA, hidePartnerASoloDetails: true, hidePartnerBSoloDetails: false)
        var phoneBProfile = CoupleProfile(activeUserRole: .partnerB, hidePartnerASoloDetails: false, hidePartnerBSoloDetails: true)
        phoneAProfile.householdName = "Jerry & Alyssa"
        phoneBProfile.householdName = "Jerry & Alyssa"

        let phoneAData = DuetWorkspaceData(lastModifiedAt: now, profile: phoneAProfile)
        let phoneBData = DuetWorkspaceData(lastModifiedAt: now.addingTimeInterval(10), profile: phoneBProfile)

        // When Phone A merges newer Phone B snapshot: Phone A keeps its own true flag AND adopts Phone B's true flag!
        let mergedOnA = WorkspaceMerger.merge(local: phoneAData, remote: phoneBData)
        XCTAssertEqual(mergedOnA.profile.activeUserRole, .partnerA)
        XCTAssertTrue(mergedOnA.profile.hidePartnerASoloDetails)
        XCTAssertTrue(mergedOnA.profile.hidePartnerBSoloDetails)
    }
}
