import XCTest
@testable import DuetCore

final class MoneyDateEngineTests: XCTestCase {

    func testMoneyDateReportGeneratesVibeScoreAndInsightsForDemoCouple() {
        let refDate = DateHelpers.date(year: 2026, month: 12, day: 20)
        let data = DemoDataFactory.makeDemoWorkspace(referenceDate: refDate)
        let month = MonthKey(date: refDate)

        let report = MoneyDateEngine.generateReport(
            for: month,
            profile: data.profile,
            accounts: data.accounts,
            transactions: data.transactions,
            settlements: data.settlements,
            categories: data.categories,
            budgets: data.budgets,
            recurring: data.recurringItems,
            goals: data.goals,
            referenceDate: refDate
        )

        XCTAssertTrue((20...99).contains(report.vibeScore))
        XCTAssertGreaterThan(report.totalIncome, 0)
        XCTAssertGreaterThan(report.totalSpending, 0)
        XCTAssertGreaterThan(report.netWorthEnd, 0)
        XCTAssertGreaterThan(report.netWorthDelta, 0)
        XCTAssertGreaterThanOrEqual(report.treatsGiven, 2)
        XCTAssertNotNil(report.topCategory)
        XCTAssertFalse(report.insights.isEmpty)
        XCTAssertFalse(report.suggestedMoneyDatePrompt.isEmpty)
    }
}
