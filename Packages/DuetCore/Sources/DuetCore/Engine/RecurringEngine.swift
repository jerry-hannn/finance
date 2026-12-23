import Foundation

public struct RecurringSummary: Equatable, Sendable {
    public let totalMonthlyFixed: Decimal
    public let totalMonthlySubscriptions: Decimal
    public let totalAnnualSubscriptions: Decimal
    public let upcomingWithin30Days: [RecurringItem]
    public let dueSoonCount: Int
}

/// Manages recurring bills, subscriptions, due-date advancement, and one-tap payment logging.
public enum RecurringEngine {

    public static func advanceDate(
        from date: Date,
        frequency: RecurrenceFrequency,
        calendar: Calendar = .current
    ) -> Date {
        switch frequency {
        case .weekly:
            return calendar.date(byAdding: .day, value: 7, to: date) ?? date
        case .biweekly:
            return calendar.date(byAdding: .day, value: 14, to: date) ?? date
        case .monthly:
            return calendar.date(byAdding: .month, value: 1, to: date) ?? date
        case .quarterly:
            return calendar.date(byAdding: .month, value: 3, to: date) ?? date
        case .yearly:
            return calendar.date(byAdding: .year, value: 1, to: date) ?? date
        }
    }

    /// Summarizes recurring commitments filtered by HouseholdLens.
    public static func summary(
        items: [RecurringItem],
        lens: HouseholdLens,
        profile: CoupleProfile,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> RecurringSummary {
        let active = items.filter(\.isActive)
        var monthlyFixed: Decimal = 0
        var monthlySubs: Decimal = 0
        var annualSubs: Decimal = 0

        for item in active {
            let syntheticTx = Transaction(
                date: item.nextDueDate,
                merchant: item.name,
                amount: item.amount,
                kind: .expense,
                categoryId: item.categoryId,
                accountId: item.accountId,
                paidBy: item.paidBy,
                split: item.split
            )
            let effOnce = SplitEngine.effectiveAmount(for: syntheticTx, lens: lens, profile: profile)
            guard effOnce > 0 else { continue }
            let annualized = effOnce * item.frequency.occurrencesPerYear
            let monthly = annualized / 12

            monthlyFixed += monthly
            if item.isSubscription {
                monthlySubs += monthly
                annualSubs += annualized
            }
        }

        let upcoming = active
            .filter { DateHelpers.daysBetween(referenceDate, $0.nextDueDate, calendar: calendar) <= 30 }
            .sorted { $0.nextDueDate < $1.nextDueDate }

        let dueSoon = upcoming.filter {
            DateHelpers.daysBetween(referenceDate, $0.nextDueDate, calendar: calendar) <= 7
        }.count

        return RecurringSummary(
            totalMonthlyFixed: CurrencyFormatter.roundCents(monthlyFixed),
            totalMonthlySubscriptions: CurrencyFormatter.roundCents(monthlySubs),
            totalAnnualSubscriptions: CurrencyFormatter.roundCents(annualSubs),
            upcomingWithin30Days: upcoming,
            dueSoonCount: dueSoon
        )
    }

    /// Creates a real Transaction from a RecurringItem and returns the updated RecurringItem with advanced nextDueDate.
    public static func logPayment(
        for item: RecurringItem,
        paidDate: Date = Date(),
        calendar: Calendar = .current
    ) -> (transaction: Transaction, updatedItem: RecurringItem) {
        let tx = Transaction(
            date: paidDate,
            merchant: item.name,
            amount: item.amount,
            kind: .expense,
            categoryId: item.categoryId,
            accountId: item.accountId,
            paidBy: item.paidBy,
            split: item.split,
            isReviewed: true,
            isRecurring: true,
            tags: item.isSubscription ? ["subscription"] : ["bill"],
            notes: "Logged from recurring schedule"
        )
        var nextItem = item
        nextItem.lastPaidDate = paidDate
        nextItem.nextDueDate = advanceDate(from: item.nextDueDate, frequency: item.frequency, calendar: calendar)
        return (tx, nextItem)
    }
}
