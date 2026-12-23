import Foundation

/// A single contribution logged toward a shared or solo financial goal.
public struct GoalContribution: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var partner: PartnerRole
    public var amount: Decimal
    public var note: String

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        partner: PartnerRole,
        amount: Decimal,
        note: String = ""
    ) {
        self.id = id
        self.date = date
        self.partner = partner
        self.amount = abs(amount)
        self.note = note
    }
}

/// Shared couple or personal savings goal (e.g., Japan Trip, Emergency Fund, Apartment Deposit).
public struct FinancialGoal: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var emoji: String
    public var colorHex: String
    public var targetAmount: Decimal
    public var currentAmount: Decimal
    public var targetDate: Date?
    public var monthlyContributionTarget: Decimal
    public var ownership: AccountOwnership
    public var linkedAccountId: UUID?
    public var contributions: [GoalContribution]

    public init(
        id: UUID = UUID(),
        name: String,
        emoji: String,
        colorHex: String = "#34F5C5",
        targetAmount: Decimal,
        currentAmount: Decimal = 0,
        targetDate: Date? = nil,
        monthlyContributionTarget: Decimal = 0,
        ownership: AccountOwnership = .joint,
        linkedAccountId: UUID? = nil,
        contributions: [GoalContribution] = []
    ) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.colorHex = colorHex
        self.targetAmount = max(1, targetAmount)
        self.currentAmount = max(0, currentAmount)
        self.targetDate = targetDate
        self.monthlyContributionTarget = max(0, monthlyContributionTarget)
        self.ownership = ownership
        self.linkedAccountId = linkedAccountId
        self.contributions = contributions
    }

    public var progressRatio: Double {
        guard targetAmount > 0 else { return 0 }
        let cur = NSDecimalNumber(decimal: currentAmount).doubleValue
        let tar = NSDecimalNumber(decimal: targetAmount).doubleValue
        return min(max(cur / tar, 0), 1.0)
    }

    public var remainingAmount: Decimal {
        max(0, targetAmount - currentAmount)
    }

    public var isCompleted: Bool {
        currentAmount >= targetAmount
    }

    /// Total logged contributions by a specific partner.
    public func contributedAmount(by partner: PartnerRole) -> Decimal {
        contributions
            .filter { $0.partner == partner }
            .reduce(Decimal(0)) { $0 + $1.amount }
    }

    /// Estimated months remaining at the configured monthlyContributionTarget.
    public var estimatedMonthsRemaining: Int? {
        guard !isCompleted else { return 0 }
        guard monthlyContributionTarget > 0 else { return nil }
        let rem = NSDecimalNumber(decimal: remainingAmount).doubleValue
        let rate = NSDecimalNumber(decimal: monthlyContributionTarget).doubleValue
        return Int(ceil(rem / rate))
    }

    /// Milestone badge reached (25%, 50%, 75%, 100%).
    public var milestoneBadge: String? {
        let pct = progressRatio * 100
        if pct >= 100 { return "Goal Unlocked 🎉" }
        if pct >= 75 { return "Final Stretch 🔥" }
        if pct >= 50 { return "Halfway There ✨" }
        if pct >= 25 { return "Momentum Built 🚀" }
        return nil
    }
}
