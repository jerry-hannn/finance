import XCTest
@testable import DuetCore

final class NotificationEngineTests: XCTestCase {

    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeWorkspace(
        activeUserRole: PartnerRole = .partnerA,
        transactions: [Transaction] = [],
        settlements: [Settlement] = [],
        recurringItems: [RecurringItem] = []
    ) -> DuetWorkspaceData {
        var profile = CoupleProfile(
            householdName: "Jerry & Alyssa",
            partnerA: Partner(role: .partnerA, name: "Jerry", accentHex: "#34D399", monthlyNetIncome: 7500),
            partnerB: Partner(role: .partnerB, name: "Alyssa", accentHex: "#A78BFA", monthlyNetIncome: 6800),
            activeUserRole: activeUserRole
        )
        profile.hasCompletedOnboarding = true
        return DuetWorkspaceData(
            profile: profile,
            accounts: [],
            holdings: [],
            categories: DefaultCategories.all,
            transactions: transactions,
            settlements: settlements,
            budgets: [],
            recurringItems: recurringItems,
            goals: [],
            rules: []
        )
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        var comps = DateComponents()
        comps.calendar = utcCalendar
        comps.timeZone = utcCalendar.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        return utcCalendar.date(from: comps)!
    }

    // MARK: - 1. Month-End Settle Up Reminders

    func testSettleUpSchedulesExactLastDayAcrossDifferentMonthLengthsAndLeapYear() {
        let workspace = makeWorkspace(
            transactions: [
                Transaction(
                    date: makeDate(year: 2027, month: 12, day: 10),
                    merchant: "Trader Joe's",
                    amount: 200,
                    kind: .expense,
                    categoryId: DefaultCategories.groceriesId,
                    accountId: UUID(),
                    paidBy: .partnerB,
                    split: .even,
                    isReviewed: true
                )
            ]
        )

        let prefs = DuetNotificationPreferences(
            isEnabled: true,
            settleUpReminderEnabled: true,
            settleUpScheduleDay: .lastDayOfMonth,
            settleUpHour: 19,
            settleUpMinute: 30
        )

        // Dec 15, 2027 -> Dec 31, Jan 31, Feb 29 (2028 is leap year!), Mar 31, Apr 30, May 31
        let ref = makeDate(year: 2027, month: 12, day: 15, hour: 10)
        let specs = NotificationEngine.settleUpReminders(
            workspace: workspace,
            preferences: prefs,
            referenceDate: ref,
            monthsAhead: 6,
            calendar: utcCalendar
        )

        XCTAssertEqual(specs.count, 6)
        XCTAssertEqual(specs[0].fireDateComponents.year, 2027)
        XCTAssertEqual(specs[0].fireDateComponents.month, 12)
        XCTAssertEqual(specs[0].fireDateComponents.day, 31)
        XCTAssertEqual(specs[0].fireDateComponents.hour, 19)
        XCTAssertEqual(specs[0].fireDateComponents.minute, 30)
        XCTAssertEqual(specs[0].title, "Settle up for December")
        XCTAssertTrue(specs[0].body.contains("You owe Alyssa $100.00"))
        XCTAssertEqual(specs[0].destination, .settleUp)

        // Leap year February 2028 -> Feb 29
        XCTAssertEqual(specs[2].fireDateComponents.year, 2028)
        XCTAssertEqual(specs[2].fireDateComponents.month, 2)
        XCTAssertEqual(specs[2].fireDateComponents.day, 29)
        XCTAssertEqual(specs[2].title, "Time to settle up for February")

        // April 2028 -> Apr 30
        XCTAssertEqual(specs[4].fireDateComponents.month, 4)
        XCTAssertEqual(specs[4].fireDateComponents.day, 30)
    }

    func testSettleUpFirstOfMonthRefersToClosingPreviousMonthAndSkipsWhenEvenIfConfigured() {
        let workspace = makeWorkspace() // Balance is $0.00
        let prefs = DuetNotificationPreferences(
            isEnabled: true,
            settleUpReminderEnabled: true,
            settleUpScheduleDay: .firstOfMonth,
            settleUpHour: 10,
            settleUpMinute: 0,
            onlyNotifySettleUpWhenBalanceDue: true
        )

        let ref = makeDate(year: 2026, month: 12, day: 20, hour: 12)
        let specs = NotificationEngine.settleUpReminders(
            workspace: workspace,
            preferences: prefs,
            referenceDate: ref,
            monthsAhead: 3,
            calendar: utcCalendar
        )

        // Nearest occurrence (Jan 1 for December) skipped because tab is $0 and onlyNotifySettleUpWhenBalanceDue == true.
        XCTAssertEqual(specs.count, 3)
        XCTAssertEqual(specs[0].fireDateComponents.year, 2027)
        XCTAssertEqual(specs[0].fireDateComponents.month, 2)
        XCTAssertEqual(specs[0].fireDateComponents.day, 1)
        XCTAssertEqual(specs[0].title, "Time to settle up for January")
    }

    // MARK: - 2. Upcoming Bills & Subscriptions

    func testUpcomingBillsSchedulesLeadDaysAndFiltersOtherPartnersSoloSubscriptions() {
        let ref = makeDate(year: 2026, month: 12, day: 24, hour: 8)
        let sharedRent = RecurringItem(
            name: "Apartment Rent",
            amount: 3200,
            frequency: .monthly,
            nextDueDate: makeDate(year: 2027, month: 1, day: 1),
            categoryId: DefaultCategories.rentId,
            accountId: UUID(),
            paidBy: .partnerA,
            split: .even,
            isSubscription: false,
            isActive: true
        )
        let mySpotify = RecurringItem(
            name: "Apple One",
            amount: 19.95,
            frequency: .monthly,
            nextDueDate: makeDate(year: 2026, month: 12, day: 25),
            categoryId: DefaultCategories.subscriptionsId,
            accountId: UUID(),
            paidBy: .partnerA,
            split: .personal,
            isSubscription: true,
            isActive: true
        )
        let partnerSoloSub = RecurringItem(
            name: "Alyssa Pilates",
            amount: 180,
            frequency: .monthly,
            nextDueDate: makeDate(year: 2026, month: 12, day: 28),
            categoryId: DefaultCategories.shoppingId,
            accountId: UUID(),
            paidBy: .partnerB,
            split: .personal,
            isSubscription: true,
            isActive: true
        )

        let workspace = makeWorkspace(
            activeUserRole: .partnerA,
            recurringItems: [sharedRent, mySpotify, partnerSoloSub]
        )
        let prefs = DuetNotificationPreferences(
            isEnabled: true,
            upcomingBillsEnabled: true,
            upcomingBillsLeadDays: 2,
            upcomingBillsHour: 9
        )

        let specs = NotificationEngine.upcomingBillReminders(
            workspace: workspace,
            preferences: prefs,
            referenceDate: ref,
            horizonDays: 15,
            calendar: utcCalendar
        )

        // Partner's solo bill must not alert Jerry
        XCTAssertFalse(specs.contains(where: { $0.title.contains("Alyssa Pilates") }))

        // Apple One due Dec 25 (1 day away -> lead-2 passed, falls back cleanly to Dec 25 9:00 AM "due today")
        let appleOneSpec = specs.first(where: { $0.title.contains("Apple One") })
        XCTAssertNotNil(appleOneSpec)
        XCTAssertEqual(appleOneSpec?.title, "Apple One due today")
        XCTAssertEqual(appleOneSpec?.fireDateComponents.day, 25)
        XCTAssertEqual(appleOneSpec?.destination, DuetNotificationDestination.recurring)

        // Rent due Jan 1 -> 2 days before = Dec 30 at 9:00 AM
        let rentSpec = specs.first(where: { $0.title.contains("Apartment Rent") })
        XCTAssertNotNil(rentSpec)
        XCTAssertEqual(rentSpec?.title, "Apartment Rent due in 2 days")
        XCTAssertEqual(rentSpec?.fireDateComponents.month, 12)
        XCTAssertEqual(rentSpec?.fireDateComponents.day, 30)
        XCTAssertTrue(rentSpec?.body.contains("$3,200.00") == true)
        XCTAssertTrue(rentSpec?.body.contains("50/50 split") == true)
    }

    // MARK: - 3. Partner Updates Diff

    func testPartnerUpdatesDetectsSettlementsAUAssignmentsAndSharedSplits() {
        let existingUnreviewedId = UUID()
        let existingTx = Transaction(
            id: existingUnreviewedId,
            date: makeDate(year: 2026, month: 12, day: 23),
            merchant: "Sweetgreen",
            amount: 34,
            kind: .expense,
            categoryId: DefaultCategories.diningId,
            accountId: UUID(),
            paidBy: .partnerB,
            split: .personal,
            isReviewed: false
        )

        let before = makeWorkspace(activeUserRole: .partnerA, transactions: [existingTx])

        // Alyssa reviewed Sweetgreen as 50/50, assigned an Amex AU charge to Jerry, and settled $150 via Venmo.
        var reviewedSweetgreen = existingTx
        reviewedSweetgreen.split = .even
        reviewedSweetgreen.isReviewed = true

        let auCharge = Transaction(
            date: makeDate(year: 2026, month: 12, day: 24),
            merchant: "Uniqlo",
            amount: 85,
            kind: .expense,
            categoryId: DefaultCategories.shoppingId,
            accountId: UUID(),
            paidBy: .partnerB,
            split: SplitConfiguration(mode: .paidForPartner),
            isReviewed: true
        )

        let settlement = Settlement(
            date: makeDate(year: 2026, month: 12, day: 24),
            fromPartner: .partnerB,
            toPartner: .partnerA,
            amount: 150,
            method: .venmo
        )

        let after = makeWorkspace(
            activeUserRole: .partnerA,
            transactions: [reviewedSweetgreen, auCharge],
            settlements: [settlement]
        )

        let prefs = DuetNotificationPreferences(isEnabled: true, partnerUpdatesEnabled: true)
        let alerts = NotificationEngine.partnerUpdateNotifications(
            before: before,
            after: after,
            preferences: prefs,
            batchTag: "test"
        )

        XCTAssertEqual(alerts.count, 3)
        XCTAssertTrue(alerts.contains(where: { $0.title == "Alyssa settled up" && $0.body.contains("$150.00") }))
        XCTAssertTrue(alerts.contains(where: { $0.title == "Alyssa assigned a charge to you" && $0.body.contains("Uniqlo") }))
        XCTAssertTrue(alerts.contains(where: { $0.title == "Alyssa split Sweetgreen" && $0.body.contains("$17.00") }))
    }

    func testPartnerUpdatesBatchesMultipleSharedSwipesAndIgnoresUnreviewed() {
        let before = makeWorkspace(activeUserRole: .partnerA)
        let split1 = Transaction(
            date: makeDate(year: 2026, month: 12, day: 24),
            merchant: "Dinner",
            amount: 80,
            kind: .expense,
            categoryId: DefaultCategories.diningId,
            accountId: UUID(),
            paidBy: .partnerB,
            split: .even,
            isReviewed: true
        )
        let split2 = Transaction(
            date: makeDate(year: 2026, month: 12, day: 24),
            merchant: "Coffee",
            amount: 14,
            kind: .expense,
            categoryId: DefaultCategories.diningId,
            accountId: UUID(),
            paidBy: .partnerB,
            split: .even,
            isReviewed: true
        )
        let stillUnreviewed = Transaction(
            date: makeDate(year: 2026, month: 12, day: 24),
            merchant: "Pending Cafe",
            amount: 12,
            kind: .expense,
            categoryId: DefaultCategories.diningId,
            accountId: UUID(),
            paidBy: .partnerB,
            split: .even,
            isReviewed: false
        )

        let after = makeWorkspace(
            activeUserRole: .partnerA,
            transactions: [split1, split2, stillUnreviewed]
        )

        let prefs = DuetNotificationPreferences(isEnabled: true, partnerUpdatesEnabled: true)
        let alerts = NotificationEngine.partnerUpdateNotifications(
            before: before,
            after: after,
            preferences: prefs,
            batchTag: "batch1"
        )

        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts[0].title, "Alyssa shared 2 expenses")
        XCTAssertTrue(alerts[0].body.contains("$94.00"))
    }

    // MARK: - 4. Bank Needs Reconnect

    func testBankReconnectScopesToActivePartnerDeduplicatesAndClearsOnRecovery() {
        let jerryChaseBroken = PlaidLinkedItemSummary(
            itemId: "item-chase-jerry",
            partnerRole: .partnerA,
            institutionId: "ins_56",
            institutionName: "Chase",
            status: "login_required",
            errorMessage: "ITEM_LOGIN_REQUIRED",
            lastSyncedAt: nil
        )
        let alyssaAmexBroken = PlaidLinkedItemSummary(
            itemId: "item-amex-alyssa",
            partnerRole: .partnerB,
            institutionId: "ins_10",
            institutionName: "American Express",
            status: "login_required",
            errorMessage: "ITEM_LOGIN_REQUIRED",
            lastSyncedAt: nil
        )

        let prefs = DuetNotificationPreferences(isEnabled: true, bankReconnectEnabled: true)

        // First detection: notifies Jerry ONLY for Jerry's Chase (not Alyssa's Amex)
        let eval1 = NotificationEngine.evaluateBankReconnectNotifications(
            currentItems: [jerryChaseBroken, alyssaAmexBroken],
            alreadyNotifiedItemIds: [],
            activeRole: .partnerA,
            preferences: prefs
        )
        XCTAssertEqual(eval1.notifications.count, 1)
        XCTAssertEqual(eval1.notifications[0].title, "Reconnect Chase")
        XCTAssertEqual(eval1.notifications[0].destination, .bankSync)
        XCTAssertEqual(eval1.updatedNotifiedItemIds, ["item-chase-jerry"])

        // Second sync while still broken: deduplicated (zero spam)
        let eval2 = NotificationEngine.evaluateBankReconnectNotifications(
            currentItems: [jerryChaseBroken, alyssaAmexBroken],
            alreadyNotifiedItemIds: eval1.updatedNotifiedItemIds,
            activeRole: .partnerA,
            preferences: prefs
        )
        XCTAssertTrue(eval2.notifications.isEmpty)
        XCTAssertEqual(eval2.updatedNotifiedItemIds, ["item-chase-jerry"])

        // After Jerry reconnects Chase (status = active): dedup set clears so a future expiry alerts again
        let jerryChaseActive = PlaidLinkedItemSummary(
            itemId: "item-chase-jerry",
            partnerRole: .partnerA,
            institutionId: "ins_56",
            institutionName: "Chase",
            status: "active",
            errorMessage: nil,
            lastSyncedAt: "2026-12-24T08:00:00Z"
        )
        let eval3 = NotificationEngine.evaluateBankReconnectNotifications(
            currentItems: [jerryChaseActive, alyssaAmexBroken],
            alreadyNotifiedItemIds: eval2.updatedNotifiedItemIds,
            activeRole: .partnerA,
            preferences: prefs
        )
        XCTAssertTrue(eval3.notifications.isEmpty)
        XCTAssertTrue(eval3.updatedNotifiedItemIds.isEmpty)
    }
}
