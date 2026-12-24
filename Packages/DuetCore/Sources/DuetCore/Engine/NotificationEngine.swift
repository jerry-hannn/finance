import Foundation

/// Target destination inside Duet when a user taps a notification banner.
public enum DuetNotificationDestination: String, Codable, Hashable, Sendable {
    case settleUp
    case splitHub
    case activity
    case recurring
    case bankSync
}

/// Monthly cadence option for the Settle Up & Money Date reminder.
public enum SettleUpScheduleDay: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case lastDayOfMonth
    case firstOfMonth
    case day28
    case day15

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .lastDayOfMonth: return "Last day"
        case .firstOfMonth: return "1st"
        case .day28: return "28th"
        case .day15: return "15th"
        }
    }

    public var displayLabel: String {
        switch self {
        case .lastDayOfMonth: return "Last day of month"
        case .firstOfMonth: return "1st of month"
        case .day28: return "28th of month"
        case .day15: return "15th of month"
        }
    }

    /// Resolves the exact calendar day-of-month (handling 28/29/30/31-day months accurately).
    public func resolveDay(in month: MonthKey, calendar: Calendar = .current) -> Int {
        let maxDay = month.daysInMonth(calendar: calendar)
        switch self {
        case .lastDayOfMonth: return maxDay
        case .firstOfMonth: return 1
        case .day28: return min(28, maxDay)
        case .day15: return min(15, maxDay)
        }
    }
}

/// Device-local notification preferences persisted in UserDefaults.
public struct DuetNotificationPreferences: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var settleUpReminderEnabled: Bool
    public var settleUpScheduleDay: SettleUpScheduleDay
    public var settleUpHour: Int
    public var settleUpMinute: Int
    public var onlyNotifySettleUpWhenBalanceDue: Bool
    public var partnerUpdatesEnabled: Bool
    public var upcomingBillsEnabled: Bool
    public var upcomingBillsLeadDays: Int
    public var upcomingBillsHour: Int
    public var bankReconnectEnabled: Bool

    public init(
        isEnabled: Bool = false,
        settleUpReminderEnabled: Bool = true,
        settleUpScheduleDay: SettleUpScheduleDay = .lastDayOfMonth,
        settleUpHour: Int = 19,
        settleUpMinute: Int = 0,
        onlyNotifySettleUpWhenBalanceDue: Bool = false,
        partnerUpdatesEnabled: Bool = true,
        upcomingBillsEnabled: Bool = true,
        upcomingBillsLeadDays: Int = 2,
        upcomingBillsHour: Int = 9,
        bankReconnectEnabled: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.settleUpReminderEnabled = settleUpReminderEnabled
        self.settleUpScheduleDay = settleUpScheduleDay
        self.settleUpHour = min(max(settleUpHour, 0), 23)
        self.settleUpMinute = min(max(settleUpMinute, 0), 59)
        self.onlyNotifySettleUpWhenBalanceDue = onlyNotifySettleUpWhenBalanceDue
        self.partnerUpdatesEnabled = partnerUpdatesEnabled
        self.upcomingBillsEnabled = upcomingBillsEnabled
        self.upcomingBillsLeadDays = min(max(upcomingBillsLeadDays, 0), 7)
        self.upcomingBillsHour = min(max(upcomingBillsHour, 0), 23)
        self.bankReconnectEnabled = bankReconnectEnabled
    }

    public var activeAlertCount: Int {
        guard isEnabled else { return 0 }
        return [
            settleUpReminderEnabled,
            partnerUpdatesEnabled,
            upcomingBillsEnabled,
            bankReconnectEnabled
        ].filter { $0 }.count
    }
}

/// Calendar-scheduled notification specification ready to register with UNUserNotificationCenter.
public struct ScheduledNotificationSpec: Equatable, Identifiable, Sendable {
    public var id: String { identifier }
    public let identifier: String
    public let title: String
    public let body: String
    public let fireDateComponents: DateComponents
    public let destination: DuetNotificationDestination

    public init(
        identifier: String,
        title: String,
        body: String,
        fireDateComponents: DateComponents,
        destination: DuetNotificationDestination
    ) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.fireDateComponents = fireDateComponents
        self.destination = destination
    }
}

/// Immediate event-driven notification specification (partner updates, bank reconnect, test preview).
public struct ImmediateNotificationSpec: Equatable, Identifiable, Sendable {
    public var id: String { identifier }
    public let identifier: String
    public let title: String
    public let body: String
    public let destination: DuetNotificationDestination

    public init(
        identifier: String,
        title: String,
        body: String,
        destination: DuetNotificationDestination
    ) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.destination = destination
    }
}

/// Output of evaluating linked bank statuses for reconnect alerts with deduplication state.
public struct BankReconnectNotificationEvaluation: Equatable, Sendable {
    public let notifications: [ImmediateNotificationSpec]
    public let updatedNotifiedItemIds: Set<String>

    public init(
        notifications: [ImmediateNotificationSpec],
        updatedNotifiedItemIds: Set<String>
    ) {
        self.notifications = notifications
        self.updatedNotifiedItemIds = updatedNotifiedItemIds
    }
}

/// Pure, deterministic notification planner and sync-diff engine for Duet.
/// Covers:
/// 1. Month-End Settle Up & Money Date reminders (exact day math across 28/29/30/31-day months)
/// 2. Partner Updates (settlements, shared splits, and AU-card assignments from two-phone sync)
/// 3. Upcoming Bills & Subscriptions (lead-day reminders from RecurringItem schedules)
/// 4. Bank Reconnect alerts (scoped to the signed-in partner's linked institutions with dedup)
public enum NotificationEngine {
    public static let settleUpIdentifierPrefix = "duet.settleup."
    public static let billIdentifierPrefix = "duet.bill."
    public static let partnerIdentifierPrefix = "duet.partner."
    public static let bankReconnectIdentifierPrefix = "duet.bankreconnect."
    public static let testIdentifier = "duet.test.preview"

    // MARK: - 1. Month-End Settle Up & Money Date Reminders

    /// Generates upcoming concrete calendar triggers for the next `monthsAhead` settle-up reminders.
    /// Scheduling concrete year/month/day triggers ensures "last day of month" fires accurately on
    /// Feb 28/29, Apr 30, and Dec 31, while letting the nearest occurrence include the live tab balance.
    public static func settleUpReminders(
        workspace: DuetWorkspaceData,
        preferences: DuetNotificationPreferences,
        referenceDate: Date = Date(),
        monthsAhead: Int = 6,
        calendar: Calendar = .current
    ) -> [ScheduledNotificationSpec] {
        guard preferences.isEnabled, preferences.settleUpReminderEnabled, monthsAhead > 0 else {
            return []
        }

        let profile = workspace.profile
        let activeRole = profile.activeUserRole
        let partnerRole = profile.otherRole(from: activeRole)
        let partnerName = profile.partner(for: partnerRole).name
        let balance = SplitEngine.computeBalanceSummary(
            transactions: workspace.transactions,
            settlements: workspace.settlements,
            profile: profile
        )

        let currentMonth = MonthKey(date: referenceDate, calendar: calendar)
        var results: [ScheduledNotificationSpec] = []
        var evaluatedFirstUpcoming = false

        for offset in 0...(monthsAhead + 2) {
            if results.count >= monthsAhead { break }

            let fireMonth = currentMonth.addingMonths(offset, calendar: calendar)
            let day = preferences.settleUpScheduleDay.resolveDay(in: fireMonth, calendar: calendar)

            var lookupComps = DateComponents()
            lookupComps.calendar = calendar
            lookupComps.timeZone = calendar.timeZone
            lookupComps.year = fireMonth.year
            lookupComps.month = fireMonth.month
            lookupComps.day = day
            lookupComps.hour = preferences.settleUpHour
            lookupComps.minute = preferences.settleUpMinute
            lookupComps.second = 0

            guard let fireDate = calendar.date(from: lookupComps), fireDate > referenceDate else {
                continue
            }

            let closingMonth = preferences.settleUpScheduleDay == .firstOfMonth
                ? fireMonth.addingMonths(-1, calendar: calendar)
                : fireMonth
            let closingMonthName = monthName(for: closingMonth, calendar: calendar)

            let isNearestUpcoming = !evaluatedFirstUpcoming
            evaluatedFirstUpcoming = true

            let title: String
            let body: String

            if isNearestUpcoming {
                if balance.isAllSquare {
                    if preferences.onlyNotifySettleUpWhenBalanceDue {
                        continue
                    }
                    title = "All settled for \(closingMonthName)"
                    body = "You and \(partnerName) are even. Open Duet for your monthly recap."
                } else {
                    let formattedOwed = CurrencyFormatter.format(balance.amountOwed, currencyCode: profile.currencyCode)
                    title = "Settle up for \(closingMonthName)"
                    if balance.debtor == activeRole {
                        body = "You owe \(partnerName) \(formattedOwed). Tap to settle up."
                    } else {
                        body = "\(partnerName) owes you \(formattedOwed). Tap to settle up."
                    }
                }
            } else {
                title = "Time to settle up for \(closingMonthName)"
                body = "Review your shared tab with \(partnerName) and settle up."
            }

            var triggerComps = DateComponents()
            triggerComps.year = fireMonth.year
            triggerComps.month = fireMonth.month
            triggerComps.day = day
            triggerComps.hour = preferences.settleUpHour
            triggerComps.minute = preferences.settleUpMinute

            results.append(
                ScheduledNotificationSpec(
                    identifier: "\(settleUpIdentifierPrefix)\(fireMonth.id)",
                    title: title,
                    body: body,
                    fireDateComponents: triggerComps,
                    destination: .settleUp
                )
            )
        }

        return results
    }

    /// Generates a live preview notification for the Settings "Send Test" action.
    public static func testNotificationPreview(
        workspace: DuetWorkspaceData,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> ImmediateNotificationSpec {
        let profile = workspace.profile
        let activeRole = profile.activeUserRole
        let partnerRole = profile.otherRole(from: activeRole)
        let partnerName = profile.partner(for: partnerRole).name
        let currentMonthName = monthName(for: MonthKey(date: referenceDate, calendar: calendar), calendar: calendar)
        let balance = SplitEngine.computeBalanceSummary(
            transactions: workspace.transactions,
            settlements: workspace.settlements,
            profile: profile
        )

        if balance.isAllSquare {
            return ImmediateNotificationSpec(
                identifier: testIdentifier,
                title: "All settled for \(currentMonthName)",
                body: "You and \(partnerName) are even. Alerts are ready on this iPhone.",
                destination: .settleUp
            )
        }

        let formattedOwed = CurrencyFormatter.format(balance.amountOwed, currencyCode: profile.currencyCode)
        let body = balance.debtor == activeRole
            ? "You owe \(partnerName) \(formattedOwed). Tap to settle up."
            : "\(partnerName) owes you \(formattedOwed). Tap to settle up."

        return ImmediateNotificationSpec(
            identifier: testIdentifier,
            title: "Settle up for \(currentMonthName)",
            body: body,
            destination: .settleUp
        )
    }

    // MARK: - 2. Upcoming Bills & Subscriptions Reminders

    /// Schedules lead-day reminders for active recurring bills & subscriptions relevant to the signed-in partner.
    /// Excludes the other partner's strictly solo recurring items.
    public static func upcomingBillReminders(
        workspace: DuetWorkspaceData,
        preferences: DuetNotificationPreferences,
        referenceDate: Date = Date(),
        horizonDays: Int = 45,
        maxCount: Int = 30,
        calendar: Calendar = .current
    ) -> [ScheduledNotificationSpec] {
        guard preferences.isEnabled, preferences.upcomingBillsEnabled, maxCount > 0 else {
            return []
        }

        let profile = workspace.profile
        let activeRole = profile.activeUserRole
        let todayStart = calendar.startOfDay(for: referenceDate)

        var candidates: [(fireDate: Date, spec: ScheduledNotificationSpec)] = []

        for item in workspace.recurringItems where item.isActive {
            // Skip recurring bills that belong strictly solo to the other partner.
            if item.paidBy != activeRole && !item.split.mode.isSharedExperience {
                continue
            }

            // Advance stale un-logged due dates so recurring reminders stay current.
            var dueDate = item.nextDueDate
            var guardSteps = 0
            while calendar.startOfDay(for: dueDate) < todayStart && guardSteps < 24 {
                dueDate = RecurringEngine.advanceDate(from: dueDate, frequency: item.frequency, calendar: calendar)
                guardSteps += 1
            }

            var cycleCount = 0
            while cycleCount < 4 {
                let dueDayStart = calendar.startOfDay(for: dueDate)
                let daysUntilDue = DateHelpers.daysBetween(referenceDate, dueDayStart, calendar: calendar)
                if daysUntilDue > horizonDays { break }

                if daysUntilDue >= 0 {
                    let targetFireDate = resolveBillFireDate(
                        dueDayStart: dueDayStart,
                        leadDays: preferences.upcomingBillsLeadDays,
                        hour: preferences.upcomingBillsHour,
                        referenceDate: referenceDate,
                        calendar: calendar
                    )

                    if let fireDate = targetFireDate {
                        let effectiveLead = max(0, DateHelpers.daysBetween(fireDate, dueDayStart, calendar: calendar))
                        let timingPhrase: String
                        switch effectiveLead {
                        case 0: timingPhrase = "today"
                        case 1: timingPhrase = "tomorrow"
                        default: timingPhrase = "in \(effectiveLead) days"
                        }

                        let formattedAmount = CurrencyFormatter.format(item.amount, currencyCode: profile.currencyCode)
                        let detailLabel: String
                        switch item.split.mode {
                        case .even:
                            detailLabel = "50/50 split"
                        case .personal:
                            detailLabel = item.isSubscription ? "Subscription" : "Bill"
                        case .treat:
                            detailLabel = "Shared"
                        default:
                            detailLabel = "Shared \(item.isSubscription ? "subscription" : "bill")"
                        }

                        let fireComps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
                        let dueKey = DateHelpers.isoDayString(for: dueDayStart, calendar: calendar)
                        let identifier = "\(billIdentifierPrefix)\(item.id.uuidString.lowercased()).\(dueKey)"

                        let spec = ScheduledNotificationSpec(
                            identifier: identifier,
                            title: "\(item.name) due \(timingPhrase)",
                            body: "\(formattedAmount) · \(detailLabel)",
                            fireDateComponents: fireComps,
                            destination: .recurring
                        )
                        candidates.append((fireDate, spec))
                    }
                }

                dueDate = RecurringEngine.advanceDate(from: dueDate, frequency: item.frequency, calendar: calendar)
                cycleCount += 1
            }
        }

        // Deduplicate by identifier and sort chronologically, capping well below iOS's 64-notification limit.
        var seen = Set<String>()
        return candidates
            .sorted { $0.fireDate < $1.fireDate }
            .compactMap { entry in
                guard seen.insert(entry.spec.identifier).inserted else { return nil }
                return entry.spec
            }
            .prefix(maxCount)
            .map { $0 }
    }

    private static func resolveBillFireDate(
        dueDayStart: Date,
        leadDays: Int,
        hour: Int,
        referenceDate: Date,
        calendar: Calendar
    ) -> Date? {
        if let preferredDay = calendar.date(byAdding: .day, value: -leadDays, to: dueDayStart),
           let preferredFire = dateAt(day: preferredDay, hour: hour, minute: 0, calendar: calendar),
           preferredFire > referenceDate {
            return preferredFire
        }

        // If the lead-day window already passed (e.g., bill added the day before it's due),
        // fall back cleanly to the morning of the due date if it hasn't passed yet.
        if let dueMorning = dateAt(day: dueDayStart, hour: hour, minute: 0, calendar: calendar),
           dueMorning > referenceDate {
            return dueMorning
        }

        return nil
    }

    // MARK: - 3. Partner Updates (Two-Phone Sync Diff)

    /// Compares pre-merge and post-merge workspaces after a remote sync to emit crisp,
    /// batched notifications for partner settlements, AU-card assignments, and newly split expenses.
    public static func partnerUpdateNotifications(
        before: DuetWorkspaceData,
        after: DuetWorkspaceData,
        preferences: DuetNotificationPreferences,
        batchTag: String = UUID().uuidString.prefix(8).lowercased()
    ) -> [ImmediateNotificationSpec] {
        guard preferences.isEnabled, preferences.partnerUpdatesEnabled else {
            return []
        }

        let profile = after.profile
        let activeRole = profile.activeUserRole
        let partnerRole = profile.otherRole(from: activeRole)
        let partnerName = profile.partner(for: partnerRole).name
        let currencyCode = profile.currencyCode

        var alerts: [ImmediateNotificationSpec] = []

        // 1. Newly recorded settlements from remote sync
        let beforeSettlementIds = Set(before.settlements.map(\.id))
        let newSettlements = after.settlements.filter { settlement in
            !beforeSettlementIds.contains(settlement.id)
                && !after.deletedRecordIds.contains(settlement.id)
        }

        if newSettlements.count == 1, let settlement = newSettlements.first {
            let formatted = CurrencyFormatter.format(settlement.amount, currencyCode: currencyCode)
            let title: String
            let body: String
            if settlement.fromPartner == partnerRole {
                title = "\(partnerName) settled up"
                body = "\(partnerName) paid you \(formatted) via \(settlement.method.rawValue)."
            } else {
                title = "Settlement recorded"
                body = "\(partnerName) logged your \(formatted) payment via \(settlement.method.rawValue)."
            }
            alerts.append(
                ImmediateNotificationSpec(
                    identifier: "\(partnerIdentifierPrefix)settlement.\(settlement.id.uuidString.lowercased())",
                    title: title,
                    body: body,
                    destination: .splitHub
                )
            )
        } else if newSettlements.count > 1 {
            let total = newSettlements.reduce(Decimal(0)) { $0 + $1.amount }
            let formattedTotal = CurrencyFormatter.format(total, currencyCode: currencyCode)
            alerts.append(
                ImmediateNotificationSpec(
                    identifier: "\(partnerIdentifierPrefix)settlements.\(batchTag)",
                    title: "\(partnerName) recorded \(newSettlements.count) settlements",
                    body: "\(formattedTotal) total — tap to view your balance.",
                    destination: .splitHub
                )
            )
        }

        // 2. Newly reviewed AU-card assignments & newly shared expenses
        let beforeTxById = Dictionary(uniqueKeysWithValues: before.transactions.map { ($0.id, $0) })
        let excludedCategoryIds = Set(after.categories.filter(\.isExcludedFromBudget).map(\.id))

        var assignedToMe: [Transaction] = []
        var newlyShared: [Transaction] = []

        for tx in after.transactions {
            guard tx.kind == .expense,
                  tx.isReviewed,
                  !after.deletedRecordIds.contains(tx.id),
                  !profile.isBeforeTrackingStart(tx.date),
                  !excludedCategoryIds.contains(tx.categoryId),
                  !profile.isTransactionMaskedForActiveViewer(tx) else {
                continue
            }

            let previous = beforeTxById[tx.id]

            // Case A: Partner assigned a charge on their card 100% to you (e.g., AU card spend)
            if tx.paidBy == partnerRole && tx.split.mode == .paidForPartner {
                let wasAlreadyAssigned = previous.map {
                    $0.isReviewed && $0.paidBy == partnerRole && $0.split.mode == .paidForPartner
                } ?? false
                if !wasAlreadyAssigned {
                    assignedToMe.append(tx)
                }
                continue
            }

            // Case B: Partner split or shared an expense (50/50, custom, exact, itemized, treat)
            if tx.split.mode != .personal && tx.split.mode != .paidForPartner {
                let wasAlreadyShared = previous.map {
                    $0.isReviewed && $0.split.mode != .personal && $0.split.mode != .paidForPartner
                } ?? false
                if !wasAlreadyShared {
                    newlyShared.append(tx)
                }
            }
        }

        if assignedToMe.count == 1, let tx = assignedToMe.first {
            let formatted = CurrencyFormatter.format(tx.amount, currencyCode: currencyCode)
            alerts.append(
                ImmediateNotificationSpec(
                    identifier: "\(partnerIdentifierPrefix)au.\(tx.id.uuidString.lowercased())",
                    title: "\(partnerName) assigned a charge to you",
                    body: "\(tx.merchant) (\(formatted)) on \(partnerName)'s card.",
                    destination: .splitHub
                )
            )
        } else if assignedToMe.count > 1 {
            let total = assignedToMe.reduce(Decimal(0)) { $0 + $1.amount }
            let formattedTotal = CurrencyFormatter.format(total, currencyCode: currencyCode)
            alerts.append(
                ImmediateNotificationSpec(
                    identifier: "\(partnerIdentifierPrefix)au.\(batchTag)",
                    title: "\(partnerName) assigned \(assignedToMe.count) charges to you",
                    body: "\(formattedTotal) total — tap to review.",
                    destination: .splitHub
                )
            )
        }

        if newlyShared.count == 1, let tx = newlyShared.first {
            let formattedTotal = CurrencyFormatter.format(tx.amount, currencyCode: currencyCode)
            let split = SplitEngine.computeSplit(for: tx, profile: profile)
            let myShare = CurrencyFormatter.format(split.share(for: activeRole), currencyCode: currencyCode)

            let title: String
            let body: String
            if tx.split.mode == .treat && tx.paidBy == partnerRole {
                title = "\(partnerName) treated you"
                body = "\(tx.merchant) (\(formattedTotal)) is on \(partnerName)."
            } else {
                title = "\(partnerName) split \(tx.merchant)"
                body = "\(formattedTotal) total · your share is \(myShare)."
            }

            alerts.append(
                ImmediateNotificationSpec(
                    identifier: "\(partnerIdentifierPrefix)split.\(tx.id.uuidString.lowercased())",
                    title: title,
                    body: body,
                    destination: .splitHub
                )
            )
        } else if newlyShared.count > 1 {
            let total = newlyShared.reduce(Decimal(0)) { $0 + $1.amount }
            let formattedTotal = CurrencyFormatter.format(total, currencyCode: currencyCode)
            alerts.append(
                ImmediateNotificationSpec(
                    identifier: "\(partnerIdentifierPrefix)splits.\(batchTag)",
                    title: "\(partnerName) shared \(newlyShared.count) expenses",
                    body: "\(formattedTotal) total — tap to view your split.",
                    destination: .splitHub
                )
            )
        }

        return alerts
    }

    // MARK: - 4. Bank Needs Reconnect Alerts

    /// Detects the signed-in partner's linked institutions entering `login_required` or `error` state.
    /// Deduplicates via `alreadyNotifiedItemIds` and automatically clears items once they recover.
    public static func evaluateBankReconnectNotifications(
        currentItems: [PlaidLinkedItemSummary],
        alreadyNotifiedItemIds: Set<String>,
        activeRole: PartnerRole,
        preferences: DuetNotificationPreferences
    ) -> BankReconnectNotificationEvaluation {
        let needingReauth = currentItems.filter { item in
            item.partnerRole == activeRole
                && (item.needsReauth || item.status.lowercased() == "error")
        }
        let currentReauthIds = Set(needingReauth.map(\.itemId))

        // Always drop recovered items from the dedup set so future re-auth expirations alert again.
        var updatedNotified = alreadyNotifiedItemIds.intersection(currentReauthIds)

        guard preferences.isEnabled, preferences.bankReconnectEnabled else {
            return BankReconnectNotificationEvaluation(
                notifications: [],
                updatedNotifiedItemIds: updatedNotified
            )
        }

        let newlyBroken = needingReauth.filter { !updatedNotified.contains($0.itemId) }
        guard !newlyBroken.isEmpty else {
            return BankReconnectNotificationEvaluation(
                notifications: [],
                updatedNotifiedItemIds: updatedNotified
            )
        }

        for item in newlyBroken {
            updatedNotified.insert(item.itemId)
        }

        let notifications: [ImmediateNotificationSpec]
        if newlyBroken.count == 1, let item = newlyBroken.first {
            notifications = [
                ImmediateNotificationSpec(
                    identifier: "\(bankReconnectIdentifierPrefix)\(item.itemId)",
                    title: "Reconnect \(item.institutionName)",
                    body: "Sign in again to keep \(item.institutionName) syncing.",
                    destination: .bankSync
                )
            ]
        } else {
            let names = newlyBroken.map(\.institutionName).joined(separator: ", ")
            let joinedIds = newlyBroken.map(\.itemId).sorted().joined(separator: "-")
            notifications = [
                ImmediateNotificationSpec(
                    identifier: "\(bankReconnectIdentifierPrefix)batch.\(joinedIds)",
                    title: "\(newlyBroken.count) banks need reconnect",
                    body: "Sign in again for \(names) to keep syncing.",
                    destination: .bankSync
                )
            ]
        }

        return BankReconnectNotificationEvaluation(
            notifications: notifications,
            updatedNotifiedItemIds: updatedNotified
        )
    }

    // MARK: - Helpers

    private static func dateAt(
        day: Date,
        hour: Int,
        minute: Int,
        calendar: Calendar
    ) -> Date? {
        var comps = calendar.dateComponents([.year, .month, .day], from: day)
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps)
    }

    private static func monthName(for month: MonthKey, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMMM"
        return formatter.string(from: month.startDate(calendar: calendar))
    }
}
