import Foundation

/// Billing cadence for recurring bills, rent, and subscriptions.
public enum RecurrenceFrequency: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case weekly
    case biweekly
    case monthly
    case quarterly
    case yearly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .weekly: return "Weekly"
        case .biweekly: return "Every 2 Weeks"
        case .monthly: return "Monthly"
        case .quarterly: return "Quarterly"
        case .yearly: return "Yearly"
        }
    }

    /// Multiplier to convert one billing occurrence into an annualized cost.
    public var occurrencesPerYear: Decimal {
        switch self {
        case .weekly: return 52
        case .biweekly: return 26
        case .monthly: return 12
        case .quarterly: return 4
        case .yearly: return 1
        }
    }
}

/// Recurring bill or subscription (Monarch & Copilot Recurring tracker) with built-in couple auto-split.
public struct RecurringItem: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var iconName: String
    public var amount: Decimal
    public var frequency: RecurrenceFrequency
    public var nextDueDate: Date
    public var categoryId: UUID
    public var accountId: UUID
    public var paidBy: PartnerRole
    public var split: SplitConfiguration
    public var isSubscription: Bool
    public var isActive: Bool
    public var lastPaidDate: Date?

    public init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "repeat",
        amount: Decimal,
        frequency: RecurrenceFrequency = .monthly,
        nextDueDate: Date,
        categoryId: UUID,
        accountId: UUID,
        paidBy: PartnerRole = .partnerA,
        split: SplitConfiguration = .even,
        isSubscription: Bool = true,
        isActive: Bool = true,
        lastPaidDate: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.amount = abs(amount)
        self.frequency = frequency
        self.nextDueDate = nextDueDate
        self.categoryId = categoryId
        self.accountId = accountId
        self.paidBy = paidBy
        self.split = split
        self.isSubscription = isSubscription
        self.isActive = isActive
        self.lastPaidDate = lastPaidDate
    }

    public var annualizedCost: Decimal {
        amount * frequency.occurrencesPerYear
    }

    public var monthlyEquivalent: Decimal {
        annualizedCost / 12
    }
}
