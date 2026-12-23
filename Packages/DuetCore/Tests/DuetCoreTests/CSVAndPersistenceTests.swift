import XCTest
@testable import DuetCore

final class CSVAndPersistenceTests: XCTestCase {

    func testCSVImportExportRoundtripWithQuotedCommas() {
        let csv = """
        Date,Merchant,Amount,Type,Category,Split,Notes
        2026-12-10,"Trader Joe's, SoHo",-92.45,Expense,Groceries,50/50,"Weekly haul, snacks"
        2026-12-01,Stripe Payroll,2900.00,Income,Paycheck,,Biweekly paycheck
        """

        let rows = CSVService.parseTransactions(from: csv)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].merchant, "Trader Joe's, SoHo")
        XCTAssertEqual(rows[0].amount, Decimal(string: "92.45")!)
        XCTAssertEqual(rows[0].kind, .expense)
        XCTAssertEqual(rows[0].rawSplitMode, .even)
        XCTAssertEqual(rows[0].notes, "Weekly haul, snacks")

        XCTAssertEqual(rows[1].merchant, "Stripe Payroll")
        XCTAssertEqual(rows[1].kind, .income)
        XCTAssertEqual(rows[1].amount, 2900)

        let acct = Account(name: "Checking", institution: "Fidelity", type: .checking, ownership: .partnerA, balance: 5000)
        let store = DuetStore(data: DuetWorkspaceData(accounts: [acct]))
        let report = store.importCSVRows(rows, accountId: acct.id, paidBy: .partnerA, defaultSplitMode: .even)
        XCTAssertEqual(report.addedCount, 2)
        XCTAssertEqual(report.deduplicatedCount, 0)

        let exported = CSVService.exportTransactions(
            store.data.transactions,
            categories: store.data.categories,
            accounts: store.data.accounts,
            profile: store.data.profile
        )
        XCTAssertTrue(exported.contains("\"Trader Joe's, SoHo\""))
        XCTAssertTrue(exported.contains("Stripe Payroll"))
    }

    func testAtomicJSONPersistenceRoundtrip() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("duet_test_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let repo = DuetRepository(fileURL: tempURL)
        let refDate = DateHelpers.date(year: 2026, month: 12, day: 20)
        let original = DemoDataFactory.makeDemoWorkspace(referenceDate: refDate)

        try repo.save(original)
        let reloaded = try repo.load()

        XCTAssertNotNil(reloaded)
        XCTAssertEqual(reloaded?.profile.householdName, original.profile.householdName)
        XCTAssertEqual(reloaded?.accounts.count, original.accounts.count)
        XCTAssertEqual(reloaded?.transactions.count, original.transactions.count)
        XCTAssertEqual(reloaded?.goals.count, original.goals.count)
    }

    func testDemoPlaidSyncProviderReturnsAccountsAndTransactions() async throws {
        let provider = DemoPlaidSyncProvider()
        XCTAssertFalse(provider.isLivePlaidConfigured)
        let result = try await provider.simulateConnection(
            institutionId: "amex",
            ownership: .partnerB,
            paidBy: .partnerB,
            referenceDate: DateHelpers.date(year: 2026, month: 12, day: 20)
        )
        XCTAssertEqual(result.importedAccounts.count, 1)
        XCTAssertEqual(result.importedAccounts[0].type, .creditCard)
        XCTAssertEqual(result.importedTransactions.count, 2)
    }

    func testStoreMutationsUpdateAccountBalancesAccurately() {
        let acct = Account(name: "Sapphire", institution: "Chase", type: .creditCard, ownership: .partnerA, balance: 500)
        let store = DuetStore(data: DuetWorkspaceData(accounts: [acct]))

        let tx = Transaction(merchant: "Ramen", amount: 45, kind: .expense, categoryId: DefaultCategories.diningId, accountId: acct.id, paidBy: .partnerA, split: .even)
        store.addTransaction(tx)
        XCTAssertEqual(store.data.accounts[0].balance, 545)

        store.deleteTransaction(id: tx.id)
        XCTAssertEqual(store.data.accounts[0].balance, 500)
    }
}
