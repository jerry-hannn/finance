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

    func testFidelityCMAAndInvestmentHoldingsIngestionAndTwoPhoneDedup() {
        let store = DuetStore(data: DuetWorkspaceData(profile: CoupleProfile()))
        let feed = PlaidFeedPayload(
            items: [
                PlaidLinkedItemSummary(
                    itemId: "item_fidelity_1",
                    partnerRole: .partnerA,
                    institutionId: "ins_12",
                    institutionName: "Fidelity",
                    status: "active",
                    errorMessage: nil,
                    lastSyncedAt: "2026-12-23T18:00:00Z"
                )
            ],
            usedTrialSlots: 1,
            maxTrialSlots: 10,
            accounts: [
                PlaidSyncedAccount(
                    accountId: "fid_cma",
                    itemId: "item_fidelity_1",
                    partnerRole: .partnerA,
                    institutionName: "Fidelity",
                    name: "Cash Management Account",
                    officialName: "Fidelity Cash Management Account",
                    mask: "1111",
                    type: "investment",
                    subtype: "cash management",
                    currentBalance: 8500,
                    availableBalance: 8500,
                    creditLimit: nil,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-23T18:00:00Z"
                ),
                PlaidSyncedAccount(
                    accountId: "fid_roth",
                    itemId: "item_fidelity_1",
                    partnerRole: .partnerA,
                    institutionName: "Fidelity",
                    name: "Roth IRA",
                    officialName: "Fidelity Roth IRA",
                    mask: "2222",
                    type: "investment",
                    subtype: "roth",
                    currentBalance: 32000,
                    availableBalance: nil,
                    creditLimit: nil,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-23T18:00:00Z"
                ),
                PlaidSyncedAccount(
                    accountId: "fid_401k",
                    itemId: "item_fidelity_1",
                    partnerRole: .partnerA,
                    institutionName: "Fidelity",
                    name: "Workplace 401(k)",
                    officialName: "Company 401k Savings Plan",
                    mask: "3333",
                    type: "investment",
                    subtype: "401k",
                    currentBalance: 45000,
                    availableBalance: nil,
                    creditLimit: nil,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-23T18:00:00Z"
                )
            ],
            transactions: [
                PlaidSyncedTransaction(
                    transactionId: "inv_tx_paycheck",
                    itemId: "item_fidelity_1",
                    accountId: "fid_cma",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-20",
                    name: "DIRECT DEPOSIT PAYROLL",
                    merchantName: nil,
                    amount: -3200,
                    pending: false,
                    categoryPrimary: "INCOME",
                    categoryDetailed: "deposit"
                ),
                PlaidSyncedTransaction(
                    transactionId: "inv_tx_chase_autopay",
                    itemId: "item_fidelity_1",
                    accountId: "fid_cma",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-21",
                    name: "CHASE CREDIT CRD EPAY",
                    merchantName: nil,
                    amount: 1200,
                    pending: false,
                    categoryPrimary: nil,
                    categoryDetailed: "withdrawal"
                )
            ],
            removedTransactionIds: [],
            holdings: [
                // CMA SPAXX core cash should be skipped from Investment Portfolio so checking cash isn't double-counted
                PlaidSyncedHolding(
                    holdingKey: "fid_cma:sec_spaxx",
                    itemId: "item_fidelity_1",
                    accountId: "fid_cma",
                    partnerRole: .partnerA,
                    securityId: "sec_spaxx",
                    symbol: "SPAXX",
                    name: "Fidelity Government Money Market",
                    securityType: "mutual fund",
                    securitySubtype: "money market fund",
                    quantity: 8500,
                    institutionPrice: 1.0,
                    institutionValue: 8500,
                    costBasis: 8500
                ),
                PlaidSyncedHolding(
                    holdingKey: "fid_roth:sec_fxaix",
                    itemId: "item_fidelity_1",
                    accountId: "fid_roth",
                    partnerRole: .partnerA,
                    securityId: "sec_fxaix",
                    symbol: "FXAIX",
                    name: "Fidelity 500 Index Fund",
                    securityType: "mutual fund",
                    securitySubtype: "mutual fund",
                    quantity: 100,
                    institutionPrice: 200,
                    institutionValue: 20000,
                    costBasis: 16000
                ),
                PlaidSyncedHolding(
                    holdingKey: "fid_401k:sec_ftihx",
                    itemId: "item_fidelity_1",
                    accountId: "fid_401k",
                    partnerRole: .partnerA,
                    securityId: "sec_ftihx",
                    symbol: "FTIHX",
                    name: "Fidelity Total International Index",
                    securityType: "mutual fund",
                    securitySubtype: "mutual fund",
                    quantity: 500,
                    institutionPrice: 15,
                    institutionValue: 7500,
                    costBasis: 6000
                )
            ]
        )

        let report = store.ingestPlaidFeed(feed)
        XCTAssertEqual(report.holdingsSyncedCount, 2)
        XCTAssertEqual(report.addedCount, 2)
        XCTAssertEqual(report.autoTransferCount, 1)

        // Verify CMA mapped to .checking and Roth/401k mapped to .retirement
        let cma = store.data.accounts.first(where: { $0.externalProviderId == "fid_cma" })
        let roth = store.data.accounts.first(where: { $0.externalProviderId == "fid_roth" })
        let k401 = store.data.accounts.first(where: { $0.externalProviderId == "fid_401k" })
        XCTAssertEqual(cma?.type, .checking)
        XCTAssertEqual(roth?.type, .retirement)
        XCTAssertEqual(k401?.type, .retirement)

        // Verify FXAIX per-share cost basis = $160 ($16,000 / 100 sh) and unrealized gain = $4,000
        let fxaix = store.data.holdings.first(where: { $0.symbol == "FXAIX" })
        XCTAssertEqual(fxaix?.averageCostBasis, 160)
        XCTAssertEqual(fxaix?.marketValue, 20000)
        XCTAssertEqual(fxaix?.unrealizedGain, 4000)
        XCTAssertEqual(fxaix?.assetClass, .usEquity)

        let ftihx = store.data.holdings.first(where: { $0.symbol == "FTIHX" })
        XCTAssertEqual(ftihx?.assetClass, .intlEquity)

        // Verify independent ingestion on Phone 2 deduplicates holdings by externalId during WorkspaceMerger
        let store2 = DuetStore(data: DuetWorkspaceData(profile: CoupleProfile(activeUserRole: .partnerB)))
        store2.ingestPlaidFeed(feed)
        let merged = WorkspaceMerger.merge(local: store.data, remote: store2.data)
        XCTAssertEqual(merged.holdings.count, 2)
    }

    func testMissingCostBasisDoesNotDilutePortfolioReturnAndPreservesManualEntry() {
        let store = DuetStore(data: DuetWorkspaceData(profile: CoupleProfile()))
        let feed = PlaidFeedPayload(
            accounts: [
                PlaidSyncedAccount(
                    accountId: "fid_roth",
                    itemId: "item_fid",
                    partnerRole: .partnerA,
                    institutionName: "Fidelity",
                    name: "Roth IRA",
                    officialName: nil,
                    mask: "2222",
                    type: "investment",
                    subtype: "roth",
                    currentBalance: 1200,
                    availableBalance: nil,
                    creditLimit: nil,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-23T18:00:00Z"
                ),
                PlaidSyncedAccount(
                    accountId: "fid_401k",
                    itemId: "item_fid",
                    partnerRole: .partnerA,
                    institutionName: "Fidelity",
                    name: "Workplace 401(k)",
                    officialName: nil,
                    mask: "3333",
                    type: "investment",
                    subtype: "401k",
                    currentBalance: 10000,
                    availableBalance: nil,
                    creditLimit: nil,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-23T18:00:00Z"
                )
            ],
            holdings: [
                PlaidSyncedHolding(
                    holdingKey: "fid_roth:jepi",
                    itemId: "item_fid",
                    accountId: "fid_roth",
                    partnerRole: .partnerA,
                    securityId: "jepi",
                    symbol: "JEPI",
                    name: "JPMorgan Equity Premium Income ETF",
                    securityType: "etf",
                    quantity: 20,
                    institutionPrice: 60,
                    institutionValue: 1200,
                    costBasis: 1000 // +$200 (+20%)
                ),
                PlaidSyncedHolding(
                    holdingKey: "fid_401k:viiix",
                    itemId: "item_fid",
                    accountId: "fid_401k",
                    partnerRole: .partnerA,
                    securityId: "viiix",
                    symbol: "VIIIX",
                    name: "Vanguard Institutional Index",
                    securityType: "mutual fund",
                    quantity: 25,
                    institutionPrice: 400,
                    institutionValue: 10000,
                    costBasis: nil // Workplace 401k omits cost basis!
                )
            ]
        )

        store.ingestPlaidFeed(feed)
        let viiix = store.data.holdings.first(where: { $0.symbol == "VIIIX" })
        let jepi = store.data.holdings.first(where: { $0.symbol == "JEPI" })
        XCTAssertEqual(viiix?.hasCostBasis, false)
        XCTAssertEqual(jepi?.hasCostBasis, true)

        // Portfolio total value includes both ($11,200), while return % reflects JEPI's +20% (not diluted to +1.8%!)
        let summary = InvestmentEngine.portfolioSummary(holdings: store.data.holdings, accounts: store.data.accounts, lens: .ours)
        XCTAssertEqual(summary.totalValue, 11200)
        XCTAssertEqual(summary.unrealizedGain, 200)
        XCTAssertEqual(summary.unrealizedReturnPercent, 20.0, accuracy: 0.01)

        // User manually enters average cost basis ($320/sh) on VIIIX -> preserved across future Plaid syncs when Plaid still sends costBasis: nil
        if var edited = viiix {
            edited.averageCostBasis = 320
            edited.hasCostBasis = true
            store.updateHolding(edited)
        }
        store.ingestPlaidFeed(feed)
        let afterResync = store.data.holdings.first(where: { $0.symbol == "VIIIX" })
        XCTAssertEqual(afterResync?.hasCostBasis, true)
        XCTAssertEqual(afterResync?.averageCostBasis, 320)
        XCTAssertEqual(afterResync?.unrealizedGain, 2000)
    }

    func testRobinhoodInvestmentsBiltCardPaymentsAndTwoSidedCardDeduplication() {
        let profile = CoupleProfile(
            householdName: "Jerry & Alyssa",
            partnerA: Partner(role: .partnerA, name: "Jerry", initials: "J", accentHex: "#34D399", monthlyNetIncome: 6000),
            partnerB: Partner(role: .partnerB, name: "Alyssa", initials: "A", accentHex: "#A78BFA", monthlyNetIncome: 5000)
        )
        let store = DuetStore(data: DuetWorkspaceData(profile: profile, accounts: [], categories: DefaultCategories.all))

        let feed = PlaidFeedPayload(
            accounts: [
                PlaidSyncedAccount(
                    accountId: "fid_cma",
                    itemId: "item_fid",
                    partnerRole: .partnerA,
                    institutionName: "Fidelity",
                    name: "Cash Management (Individual - TOD)",
                    officialName: nil,
                    mask: "9012",
                    type: "depository",
                    subtype: "cash management",
                    currentBalance: 9000,
                    availableBalance: 9000,
                    creditLimit: nil,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-23T18:00:00Z"
                ),
                PlaidSyncedAccount(
                    accountId: "bilt_card",
                    itemId: "item_bilt",
                    partnerRole: .partnerA,
                    institutionName: "Bilt",
                    name: "Bilt Mastercard",
                    officialName: nil,
                    mask: "4421",
                    type: "credit",
                    subtype: "credit card",
                    currentBalance: 1200,
                    availableBalance: 8800,
                    creditLimit: 10000,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-23T18:00:00Z"
                )
            ],
            transactions: [
                // 1. Paycheck into CMA -> Income ($5,000)
                PlaidSyncedTransaction(
                    transactionId: "tx_paycheck",
                    itemId: "item_fid",
                    accountId: "fid_cma",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-15",
                    name: "DIRECT DEPOSIT EMPLOYER",
                    merchantName: nil,
                    amount: -5000,
                    pending: false,
                    categoryPrimary: "INCOME",
                    categoryDetailed: "INCOME_WAGES"
                ),
                // 2. Robinhood ACH from CMA -> Investments (.transfer), excluded from spending, tracked in Cashflow.invested
                PlaidSyncedTransaction(
                    transactionId: "tx_robinhood",
                    itemId: "item_fid",
                    accountId: "fid_cma",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-16",
                    name: "ROBINHOOD FUNDS DEBIT",
                    merchantName: "Robinhood",
                    amount: 750,
                    pending: false,
                    categoryPrimary: "TRANSFER_OUT",
                    categoryDetailed: "TRANSFER_OUT_INVESTMENT_AND_RETIREMENT_FUNDS"
                ),
                // 3. Bilt credit card payment from CMA -> Credit Card Payment (.transfer), NOT Rent!
                PlaidSyncedTransaction(
                    transactionId: "tx_bilt_cma_pmt",
                    itemId: "item_fid",
                    accountId: "fid_cma",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-18",
                    name: "ELECTRONIC FUNDS TRANSFER PAID BILT",
                    merchantName: "Bilt",
                    amount: 1200,
                    pending: false,
                    categoryPrimary: "LOAN_PAYMENTS",
                    categoryDetailed: "LOAN_PAYMENTS_CREDIT_CARD_PAYMENT"
                ),
                // 4. Matching payment credit on Bilt credit card itself -> Credit Card Payment (.transfer), NOT Income!
                PlaidSyncedTransaction(
                    transactionId: "tx_bilt_card_credit",
                    itemId: "item_bilt",
                    accountId: "bilt_card",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-18",
                    name: "ONLINE PAYMENT - THANK YOU FIDELITY",
                    merchantName: nil,
                    amount: -1200,
                    pending: false,
                    categoryPrimary: "LOAN_PAYMENTS",
                    categoryDetailed: "LOAN_PAYMENTS_CREDIT_CARD_PAYMENT"
                ),
                // 5. Real apartment rent via BiltProtect -> Rent & Housing (.expense)!
                PlaidSyncedTransaction(
                    transactionId: "tx_bilt_rent",
                    itemId: "item_fid",
                    accountId: "fid_cma",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-01",
                    name: "BPS*BILT RENT APARTMENTS",
                    merchantName: "Bilt Rent",
                    amount: 2400,
                    pending: false,
                    categoryPrimary: "RENT_AND_UTILITIES",
                    categoryDetailed: "RENT_AND_UTILITIES_RENT"
                ),
                // 6. Real card purchase on Bilt card -> counted ONCE in spending!
                PlaidSyncedTransaction(
                    transactionId: "tx_bilt_dinner",
                    itemId: "item_bilt",
                    accountId: "bilt_card",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-19",
                    name: "SWEETGREEN #42",
                    merchantName: "Sweetgreen",
                    amount: 25,
                    pending: false,
                    categoryPrimary: "FOOD_AND_DRINK",
                    categoryDetailed: "FOOD_AND_DRINK_RESTAURANT"
                ),
                // 7. Unknown merchant with no Plaid category -> Other (NEVER Dining Out!)
                PlaidSyncedTransaction(
                    transactionId: "tx_mystery",
                    itemId: "item_fid",
                    accountId: "fid_cma",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-20",
                    name: "ACME LOCAL CO-OP",
                    merchantName: "Acme Local Co-Op",
                    amount: 40,
                    pending: false,
                    categoryPrimary: nil,
                    categoryDetailed: nil
                )
            ]
        )

        store.ingestPlaidFeed(feed)

        let robinhood = store.data.transactions.first { $0.externalId == "tx_robinhood" }
        XCTAssertEqual(robinhood?.kind, .transfer)
        XCTAssertEqual(robinhood?.categoryId, DefaultCategories.investmentsId)
        XCTAssertEqual(robinhood?.isReviewed, true)

        let biltCMA = store.data.transactions.first { $0.externalId == "tx_bilt_cma_pmt" }
        XCTAssertEqual(biltCMA?.kind, .transfer)
        XCTAssertEqual(biltCMA?.categoryId, DefaultCategories.creditCardPaymentId)
        XCTAssertEqual(biltCMA?.isReviewed, true)

        let biltCardCredit = store.data.transactions.first { $0.externalId == "tx_bilt_card_credit" }
        XCTAssertEqual(biltCardCredit?.kind, .transfer)
        XCTAssertEqual(biltCardCredit?.categoryId, DefaultCategories.creditCardPaymentId)

        let biltRent = store.data.transactions.first { $0.externalId == "tx_bilt_rent" }
        XCTAssertEqual(biltRent?.kind, .expense)
        XCTAssertEqual(biltRent?.categoryId, DefaultCategories.rentId)

        let mystery = store.data.transactions.first { $0.externalId == "tx_mystery" }
        XCTAssertEqual(mystery?.kind, .expense)
        XCTAssertEqual(mystery?.categoryId, DefaultCategories.otherId)

        // Verify Cashflow: Income = $5,000, Spending = $2,465 ($2,400 rent + $25 dinner + $40 mystery), Invested = $750!
        let dec2026 = MonthKey(year: 2026, month: 12)
        let cf = FinanceAnalyticsEngine.cashflowSummary(
            for: dec2026,
            transactions: store.data.transactions,
            categories: store.data.categories,
            lens: .ours,
            profile: profile
        )
        XCTAssertEqual(cf.income, 5000)
        XCTAssertEqual(cf.spending, 2465)
        XCTAssertEqual(cf.invested, 750)
        XCTAssertEqual(cf.netSavings, 2535)

        // Verify Category Breakdown excludes Robinhood Investments and both sides of the Bilt card payment
        let breakdown = FinanceAnalyticsEngine.categoryBreakdown(
            for: dec2026,
            transactions: store.data.transactions,
            categories: store.data.categories,
            lens: .ours,
            profile: profile
        )
        XCTAssertFalse(breakdown.contains { $0.category.id == DefaultCategories.investmentsId })
        XCTAssertFalse(breakdown.contains { $0.category.id == DefaultCategories.creditCardPaymentId })
        XCTAssertEqual(breakdown.first(where: { $0.category.id == DefaultCategories.diningId })?.amount, 25)
    }

    func testSchemaV2MigrationBackfillsCategoriesAndFixesExistingRobinhoodAndBiltRows() {
        let cma = Account(name: "Fidelity CMA", institution: "Fidelity", type: .checking, ownership: .partnerA, balance: 8000)
        let legacyCategories = DefaultCategories.all.filter {
            $0.id != DefaultCategories.investmentsId
                && $0.id != DefaultCategories.creditCardPaymentId
                && $0.id != DefaultCategories.otherId
        }
        let oldRobinhood = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 10),
            merchant: "Robinhood",
            amount: 500,
            kind: .expense,
            categoryId: DefaultCategories.diningId,
            accountId: cma.id,
            paidBy: .partnerA,
            split: .personal,
            isReviewed: false
        )
        let oldBiltPayment = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 12),
            merchant: "DIRECT DEBIT BILT CARD PMT",
            amount: 1100,
            kind: .expense,
            categoryId: DefaultCategories.rentId,
            accountId: cma.id,
            paidBy: .partnerA,
            split: .personal,
            isReviewed: false
        )
        let sharedRent = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 1),
            merchant: "Bilt Rent",
            amount: 2600,
            kind: .expense,
            categoryId: DefaultCategories.rentId,
            accountId: cma.id,
            paidBy: .partnerA,
            split: .even,
            isReviewed: true
        )

        let legacyWorkspace = DuetWorkspaceData(
            schemaVersion: 2,
            accounts: [cma],
            categories: legacyCategories,
            transactions: [oldRobinhood, oldBiltPayment, sharedRent]
        )

        let store = DuetStore(data: legacyWorkspace)
        XCTAssertGreaterThanOrEqual(store.data.schemaVersion, 4)
        XCTAssertTrue(store.data.categories.contains { $0.id == DefaultCategories.investmentsId })
        XCTAssertTrue(store.data.categories.contains { $0.id == DefaultCategories.creditCardPaymentId })
        XCTAssertTrue(store.data.categories.contains { $0.id == DefaultCategories.otherId })

        let fixedRH = store.data.transactions.first { $0.id == oldRobinhood.id }
        XCTAssertEqual(fixedRH?.kind, .transfer)
        XCTAssertEqual(fixedRH?.categoryId, DefaultCategories.investmentsId)
        XCTAssertEqual(fixedRH?.isReviewed, true)

        let fixedBilt = store.data.transactions.first { $0.id == oldBiltPayment.id }
        XCTAssertEqual(fixedBilt?.kind, .transfer)
        XCTAssertEqual(fixedBilt?.categoryId, DefaultCategories.creditCardPaymentId)
        XCTAssertEqual(fixedBilt?.isReviewed, true)

        let keptRent = store.data.transactions.first { $0.id == sharedRent.id }
        XCTAssertEqual(keptRent?.kind, .expense)
        XCTAssertEqual(keptRent?.categoryId, DefaultCategories.rentId)
        XCTAssertEqual(keptRent?.split.mode, .even)
    }

    func testTrackingStartDatePrunesOlderExpensesSkipsPlaidHistoryAndAllowsReimportWhenCleared() {
        let acct = Account(
            name: "Fidelity CMA",
            institution: "Fidelity",
            type: .checking,
            ownership: .partnerA,
            balance: 5000,
            isManual: false,
            externalProviderId: "fid_cma_1"
        )
        let novExpense = Transaction(
            date: DateHelpers.date(year: 2026, month: 11, day: 28),
            merchant: "Trader Joe's",
            amount: 120,
            kind: .expense,
            categoryId: DefaultCategories.groceriesId,
            accountId: acct.id,
            paidBy: .partnerA,
            split: .even,
            isReviewed: true,
            externalId: "plaid_nov_1"
        )
        let dec1Expense = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 1),
            merchant: "Sweetgreen",
            amount: 24,
            kind: .expense,
            categoryId: DefaultCategories.diningId,
            accountId: acct.id,
            paidBy: .partnerA,
            split: .personal,
            isReviewed: false,
            externalId: "plaid_dec_1"
        )
        let dec15Expense = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 15),
            merchant: "Whole Foods",
            amount: 80,
            kind: .expense,
            categoryId: DefaultCategories.groceriesId,
            accountId: acct.id,
            paidBy: .partnerA,
            split: .even,
            isReviewed: true,
            externalId: "plaid_dec_15"
        )

        let store = DuetStore(data: DuetWorkspaceData(
            profile: CoupleProfile(),
            accounts: [acct],
            transactions: [novExpense, dec1Expense, dec15Expense]
        ))

        let decStart = DateHelpers.date(year: 2026, month: 12, day: 1)
        XCTAssertEqual(store.countTransactionsBefore(decStart), 1)

        // Setting tracking start date to Dec 1 drops Nov tx, keeps Dec 1 & Dec 15, preserves account balance & tombstones Nov tx
        let dropped = store.setTrackingStartDate(decStart, pruneOlderTransactions: true)
        XCTAssertEqual(dropped, 1)
        XCTAssertEqual(store.data.profile.trackingStartDay, "2026-12-01")
        XCTAssertEqual(store.data.transactions.count, 2)
        XCTAssertFalse(store.data.transactions.contains { $0.id == novExpense.id })
        XCTAssertTrue(store.data.deletedRecordIds.contains(novExpense.id))
        XCTAssertEqual(store.data.accounts.first?.balance, 5000)

        // Split balance only reflects Dec 15 ($80 / 2 = $40 owed to A), not dropped Nov ($120)
        let balance = SplitEngine.computeBalanceSummary(
            transactions: store.data.transactions,
            settlements: [],
            profile: store.data.profile
        )
        XCTAssertEqual(balance.netOwedToPartnerA, 40)

        // Future Plaid sync with newly linked card bringing Nov & Dec transactions skips Nov automatically!
        let newCardFeed = PlaidFeedPayload(
            items: [],
            usedTrialSlots: 2,
            maxTrialSlots: 10,
            accounts: [
                PlaidSyncedAccount(
                    accountId: "bilt_card_1",
                    itemId: "item_bilt",
                    partnerRole: .partnerA,
                    institutionName: "Bilt",
                    name: "Bilt Mastercard",
                    officialName: nil,
                    mask: "4242",
                    type: "credit",
                    subtype: "credit card",
                    currentBalance: 450,
                    availableBalance: nil,
                    creditLimit: 10000,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-23T18:00:00Z"
                )
            ],
            transactions: [
                PlaidSyncedTransaction(
                    transactionId: "bilt_nov_30",
                    itemId: "item_bilt",
                    accountId: "bilt_card_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-11-30",
                    name: "OLD NOVEMBER DINNER",
                    merchantName: "Old November Dinner",
                    amount: 95,
                    pending: false,
                    categoryPrimary: "FOOD_AND_DRINK",
                    categoryDetailed: "FOOD_AND_DRINK_RESTAURANT"
                ),
                PlaidSyncedTransaction(
                    transactionId: "bilt_dec_20",
                    itemId: "item_bilt",
                    accountId: "bilt_card_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-20",
                    name: "NEW DECEMBER COFFEE",
                    merchantName: "Blue Bottle",
                    amount: 8.50,
                    pending: false,
                    categoryPrimary: "FOOD_AND_DRINK",
                    categoryDetailed: "FOOD_AND_DRINK_COFFEE"
                )
            ],
            removedTransactionIds: [],
            holdings: []
        )

        let syncReport = store.ingestPlaidFeed(newCardFeed)
        XCTAssertEqual(syncReport.addedCount, 1)
        XCTAssertEqual(syncReport.ignoredNoiseCount, 1)
        XCTAssertFalse(store.data.transactions.contains { $0.externalId == "bilt_nov_30" })
        XCTAssertTrue(store.data.transactions.contains { $0.externalId == "bilt_dec_20" })

        // Clearing trackingStartDate allows the next Plaid sync to pull historical rows back cleanly
        _ = store.setTrackingStartDate(nil, pruneOlderTransactions: false)
        XCTAssertNil(store.data.profile.trackingStartDay)
        let reimportReport = store.ingestPlaidFeed(newCardFeed)
        XCTAssertEqual(reimportReport.addedCount, 1)
        XCTAssertTrue(store.data.transactions.contains { $0.externalId == "bilt_nov_30" })
    }

    func testWorkspaceMergerPreservesTrackingStartDateWithLWWAndExcludesOlderTransactions() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let acctId = UUID()

        // Phone A (Jerry) sets tracking start date to Dec 1 at t0 + 10s
        var jerryProfile = CoupleProfile(activeUserRole: .partnerA)
        jerryProfile.setTrackingStartDate(DateHelpers.date(year: 2026, month: 12, day: 1), updatedAt: t0.addingTimeInterval(10))
        let jerryData = DuetWorkspaceData(
            lastModifiedAt: t0.addingTimeInterval(10),
            profile: jerryProfile,
            transactions: []
        )

        // Phone B (Alyssa) was offline, swiped a Dec expense at t0 + 60s (newer workspace lastModifiedAt!),
        // and still had an unpruned Nov transaction in her local copy.
        let alyssaProfile = CoupleProfile(activeUserRole: .partnerB)
        let strayNovTx = Transaction(
            date: DateHelpers.date(year: 2026, month: 11, day: 25),
            merchant: "Old Coffee",
            amount: 6,
            kind: .expense,
            categoryId: DefaultCategories.diningId,
            accountId: acctId,
            paidBy: .partnerB,
            split: .even,
            isReviewed: true
        )
        let decTx = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 18),
            merchant: "Dec Dinner",
            amount: 60,
            kind: .expense,
            categoryId: DefaultCategories.diningId,
            accountId: acctId,
            paidBy: .partnerB,
            split: .even,
            isReviewed: true
        )
        let alyssaData = DuetWorkspaceData(
            lastModifiedAt: t0.addingTimeInterval(60),
            profile: alyssaProfile,
            transactions: [strayNovTx, decTx]
        )

        // Merging on Alyssa's phone preserves Jerry's trackingStartDay AND drops the stray Nov tx while keeping Dec Dinner!
        let mergedOnAlyssa = WorkspaceMerger.merge(local: alyssaData, remote: jerryData)
        XCTAssertEqual(mergedOnAlyssa.profile.trackingStartDay, "2026-12-01")
        XCTAssertEqual(mergedOnAlyssa.transactions.map(\.id), [decTx.id])

        // If Alyssa later explicitly turns OFF the start date at t0 + 120s, her nil overrides Jerry's older timestamp
        var clearedProfile = mergedOnAlyssa.profile
        clearedProfile.setTrackingStartDate(nil, updatedAt: t0.addingTimeInterval(120))
        let clearedAlyssa = DuetWorkspaceData(
            lastModifiedAt: t0.addingTimeInterval(120),
            profile: clearedProfile,
            transactions: [decTx]
        )
        let mergedAfterClear = WorkspaceMerger.merge(local: jerryData, remote: clearedAlyssa)
        XCTAssertNil(mergedAfterClear.profile.trackingStartDay)
    }

    func testEntertainmentCategoryBackfillAndPlaidMapping() {
        let olderCategories = DefaultCategories.all.filter { $0.id != DefaultCategories.entertainmentId }
        let store = DuetStore(data: DuetWorkspaceData(categories: olderCategories))
        XCTAssertTrue(store.data.categories.contains { $0.id == DefaultCategories.entertainmentId && $0.name == "Entertainment" })

        let plaidMapped = TransactionIngestionEngine.mapPlaidCategory(
            primary: "ENTERTAINMENT",
            detailed: "ENTERTAINMENT_MOVIES_AND_THEATERS",
            merchant: "AMC Metreon 16",
            kind: .expense,
            categories: store.data.categories
        )
        XCTAssertEqual(plaidMapped, DefaultCategories.entertainmentId)

        let keywordMapped = TransactionIngestionEngine.inferCategoryId(
            merchant: "Ticketmaster Live",
            kind: .expense,
            categories: store.data.categories
        )
        XCTAssertEqual(keywordMapped, DefaultCategories.entertainmentId)
    }

    func testTwoPhoneConcurrentPlaidIngestDeduplicatesSameExternalIdAccountsAndTransactions() {
        let biltFeed = PlaidFeedPayload(
            accounts: [
                PlaidSyncedAccount(
                    accountId: "bilt_acct_1",
                    itemId: "item_bilt",
                    partnerRole: .partnerA,
                    institutionName: "Bilt",
                    name: "Bilt Mastercard",
                    officialName: nil,
                    mask: "4421",
                    type: "credit",
                    subtype: "credit card",
                    currentBalance: 450,
                    availableBalance: 9550,
                    creditLimit: 10000,
                    isoCurrencyCode: "USD",
                    updatedAt: "2026-12-24T20:00:00Z"
                )
            ],
            transactions: [
                PlaidSyncedTransaction(
                    transactionId: "ORYqoBO3boc34y1vNDp8hPMY9LYmJ5tppM50w",
                    itemId: "item_bilt",
                    accountId: "bilt_acct_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-24",
                    name: "GoDaddy",
                    merchantName: "GoDaddy",
                    amount: 4.99,
                    pending: false,
                    categoryPrimary: "GENERAL_SERVICES",
                    categoryDetailed: nil
                )
            ]
        )

        // Simulate Jerry's phone and Alyssa's phone both ingesting the same Plaid feed independently
        let jerryStore = DuetStore(data: DuetWorkspaceData(profile: CoupleProfile(activeUserRole: .partnerA)))
        let alyssaStore = DuetStore(data: DuetWorkspaceData(profile: CoupleProfile(activeUserRole: .partnerB)))

        jerryStore.ingestPlaidFeed(biltFeed)
        alyssaStore.ingestPlaidFeed(biltFeed)

        // Jerry swipes GoDaddy 50/50 while Alyssa's phone still has it unreviewed under a different UUID
        let jerryGoDaddyId = jerryStore.data.transactions[0].id
        let alyssaGoDaddyId = alyssaStore.data.transactions[0].id
        XCTAssertNotEqual(jerryGoDaddyId, alyssaGoDaddyId)
        jerryStore.quickUpdateSplit(transactionId: jerryGoDaddyId, mode: .even)

        let merged = WorkspaceMerger.merge(local: alyssaStore.data, remote: jerryStore.data)

        // Exactly 1 Bilt account and 1 GoDaddy transaction survive; Jerry's 50/50 swipe decision is preserved;
        // duplicate account & transaction UUIDs are tombstoned so they never resurrect.
        XCTAssertEqual(merged.accounts.count, 1)
        XCTAssertEqual(merged.transactions.count, 1)
        XCTAssertEqual(merged.transactions[0].merchant, "GoDaddy")
        XCTAssertEqual(merged.transactions[0].split.mode, .even)
        XCTAssertTrue(merged.transactions[0].isReviewed)
        XCTAssertEqual(merged.transactions[0].accountId, merged.accounts[0].id)
        XCTAssertTrue(merged.deletedRecordIds.contains(alyssaGoDaddyId))
    }

    func testSchemaV4MigrationSelfHealsExistingDuplicateSyncedTransactionsAndTriggersPush() {
        let acctId = UUID()
        let biltAcct = Account(
            id: acctId,
            name: "Bilt Mastercard",
            institution: "Bilt",
            type: .creditCard,
            ownership: .partnerA,
            balance: 450,
            isManual: false,
            externalProviderId: "bilt_acct_1"
        )
        let dup1 = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 24),
            merchant: "GoDaddy",
            amount: 4.99,
            kind: .expense,
            categoryId: DefaultCategories.otherId,
            accountId: acctId,
            paidBy: .partnerA,
            split: .personal,
            isReviewed: false,
            externalId: "ORYqoBO3boc34y1vNDp8hPMY9LYmJ5tppM50w"
        )
        let dup2 = Transaction(
            date: DateHelpers.date(year: 2026, month: 12, day: 24),
            merchant: "GoDaddy",
            amount: 4.99,
            kind: .expense,
            categoryId: DefaultCategories.otherId,
            accountId: acctId,
            paidBy: .partnerA,
            split: .even,
            isReviewed: true,
            externalId: "ORYqoBO3boc34y1vNDp8hPMY9LYmJ5tppM50w"
        )

        let legacyV3 = DuetWorkspaceData(
            schemaVersion: 3,
            accounts: [biltAcct],
            categories: DefaultCategories.all,
            transactions: [dup1, dup2]
        )

        let store = DuetStore(data: legacyV3)
        XCTAssertEqual(store.data.schemaVersion, 4)
        XCTAssertTrue(store.consumeDidMigrateOnLoad())
        XCTAssertFalse(store.consumeDidMigrateOnLoad())
        XCTAssertEqual(store.data.transactions.count, 1)
        XCTAssertEqual(store.data.transactions[0].id, dup2.id)
        XCTAssertEqual(store.data.transactions[0].split.mode, .even)
        XCTAssertTrue(store.data.deletedRecordIds.contains(dup1.id))
    }

    func testUnlinkedPendingToPostedUpgradesInPlaceWhileDistinctPostedChargesStaySeparate() {
        let store = DuetStore(data: DuetWorkspaceData(accounts: [], categories: DefaultCategories.all))
        let biltAccount = PlaidSyncedAccount(
            accountId: "bilt_acct_1",
            itemId: "item_bilt",
            partnerRole: .partnerA,
            institutionName: "Bilt",
            name: "Bilt Mastercard",
            officialName: nil,
            mask: "4421",
            type: "credit",
            subtype: "credit card",
            currentBalance: 100,
            availableBalance: 9900,
            creditLimit: 10000,
            isoCurrencyCode: "USD",
            updatedAt: "2026-12-24T20:00:00Z"
        )

        // 1. Pending charge arrives on Dec 19 with processor-prefixed name
        store.ingestPlaidFeed(PlaidFeedPayload(
            accounts: [biltAccount],
            transactions: [
                PlaidSyncedTransaction(
                    transactionId: "tx_pending_gd",
                    itemId: "item_bilt",
                    accountId: "bilt_acct_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-19",
                    name: "DNH*GODADDY#32849",
                    merchantName: nil,
                    amount: 4.99,
                    pending: true,
                    categoryPrimary: "GENERAL_SERVICES",
                    categoryDetailed: nil
                )
            ]
        ))
        let pendingLocalId = store.data.transactions[0].id
        store.quickUpdateSplit(transactionId: pendingLocalId, mode: .even)

        // 2. Five days later, Bilt posts GoDaddy.com WITHOUT pendingTransactionId, AND two distinct posted coffees arrive on Dec 22 & Dec 23
        store.ingestPlaidFeed(PlaidFeedPayload(
            accounts: [biltAccount],
            transactions: [
                PlaidSyncedTransaction(
                    transactionId: "tx_posted_gd",
                    itemId: "item_bilt",
                    accountId: "bilt_acct_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-24",
                    name: "GoDaddy.com",
                    merchantName: "GoDaddy.com",
                    amount: 4.99,
                    pending: false,
                    categoryPrimary: "GENERAL_SERVICES",
                    categoryDetailed: nil
                ),
                PlaidSyncedTransaction(
                    transactionId: "tx_coffee_1",
                    itemId: "item_bilt",
                    accountId: "bilt_acct_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-22",
                    name: "BLUE BOTTLE COFFEE",
                    merchantName: "Blue Bottle Coffee",
                    amount: 5.50,
                    pending: false,
                    categoryPrimary: "FOOD_AND_DRINK",
                    categoryDetailed: "FOOD_AND_DRINK_COFFEE"
                ),
                PlaidSyncedTransaction(
                    transactionId: "tx_coffee_2",
                    itemId: "item_bilt",
                    accountId: "bilt_acct_1",
                    partnerRole: .partnerA,
                    pendingTransactionId: nil,
                    date: "2026-12-23",
                    name: "BLUE BOTTLE COFFEE",
                    merchantName: "Blue Bottle Coffee",
                    amount: 5.50,
                    pending: false,
                    categoryPrimary: "FOOD_AND_DRINK",
                    categoryDetailed: "FOOD_AND_DRINK_COFFEE"
                )
            ],
            removedTransactionIds: ["tx_pending_gd"]
        ))

        // GoDaddy upgraded in place (not duplicated, not deleted by removedTransactionIds, 50/50 split preserved!)
        let godaddyRows = store.data.transactions.filter { $0.merchant.lowercased().contains("godaddy") }
        XCTAssertEqual(godaddyRows.count, 1)
        XCTAssertEqual(godaddyRows[0].id, pendingLocalId)
        XCTAssertEqual(godaddyRows[0].externalId, "tx_posted_gd")
        XCTAssertFalse(godaddyRows[0].isPending)
        XCTAssertEqual(godaddyRows[0].split.mode, .even)

        // Both distinct posted Blue Bottle coffees are preserved!
        let coffeeRows = store.data.transactions.filter { $0.merchant.lowercased().contains("blue bottle") }
        XCTAssertEqual(coffeeRows.count, 2)
    }
}
