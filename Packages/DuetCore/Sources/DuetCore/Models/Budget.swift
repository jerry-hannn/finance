import Foundation

/// Identifies a calendar year & month (e.g., 2026-12) for monthly budgets and reports.
public struct MonthKey: Codable, Hashable, Comparable, Sendable, Identifiable {
    public var year: Int
    public var month: Int

    public var id: String { String(format: "%04d-%02d", year, month) }

    public init(year: Int, month: Int) {
        self.year = year
        self.month = min(max(month, 1), 12)
    }

    public init(date: Date, calendar: Calendar = .current) {
        let comps = calendar.dateComponents([.year, .month], from: date)
        self.year = comps.year ?? 2026
        self.month = comps.month ?? 1
    }

    public static func < (lhs: MonthKey, rhs: MonthKey) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        return lhs.month < rhs.month
    }

    public func addingMonths(_ delta: Int, calendar: Calendar = .current) -> MonthKey {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 15
        guard let base = calendar.date(from: comps),
              let shifted = calendar.date(byAdding: .month, value: delta, to: base) else {
            return self
        }
        return MonthKey(date: shifted, calendar: calendar)
    }

    public var previous: MonthKey {
        addingMonths(-1)
    }

    public var next: MonthKey {
        addingMonths(1)
    }

    public func startDate(calendar: Calendar = .current) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        return calendar.date(from: comps) ?? Date()
    }

    public func daysInMonth(calendar: Calendar = .current) -> Int {
        let start = startDate(calendar: calendar)
        return calendar.range(of: .day, in: .month, for: start)?.count ?? 30
    }

    public var displayTitle: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: startDate())
    }

    public var shortTitle: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM ''yy"
        return formatter.string(from: startDate())
    }
}

/// Monthly budget target per category with Monarch-style rollover support.
public struct BudgetItem: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var categoryId: UUID
    /// Combined household monthly limit. Under individual lenses, scaled or evaluated against true share.
    public var monthlyLimit: Decimal
    /// If true, unspent (or overspent) balance from the previous month carries over.
    public var rolloverEnabled: Bool
    /// Optional manually overridden starting rollover balance.
    public var startingRollover: Decimal

    public init(
        id: UUID = UUID(),
        categoryId: UUID,
        monthlyLimit: Decimal,
        rolloverEnabled: Bool = false,
        startingRollover: Decimal = 0
    ) {
        self.id = id
        self.categoryId = categoryId
        self.monthlyLimit = max(0, monthlyLimit)
        self.rolloverEnabled = rolloverEnabled
        self.startingRollover = startingRollover
    }
}

/// Pace health status inspired by Copilot Money's pacing indicators.
public enum BudgetPaceStatus: String, Codable, Hashable, Sendable {
    case onTrack
    case watchPace
    case overBudget

    public var label: String {
        switch self {
        case .onTrack: return "On track"
        case .watchPace: return "Pacing hot"
        case .overBudget: return "Over budget"
        }
    }
}

/// Computed evaluation of a category budget for a given month and HouseholdLens.
public struct BudgetProgress: Identifiable, Equatable, Sendable {
    public var id: UUID { category.id }
    public let category: FinanceCategory
    public let budgetItem: BudgetItem
    public let baseLimit: Decimal
    public let rolloverAmount: Decimal
    public let effectiveLimit: Decimal
    public let spent: Decimal
    public let remaining: Decimal
    /// 0.0...1.0+ spent ratio against effectiveLimit.
    public let progressRatio: Double
    /// Ideal ratio (e.g. day 15 of 30 = 0.50).
    public let idealPaceRatio: Double
    public let status: BudgetPaceStatus

    public init(
        category: FinanceCategory,
        budgetItem: BudgetItem,
        baseLimit: Decimal,
        rolloverAmount: Decimal,
        effectiveLimit: Decimal,
        spent: Decimal,
        remaining: Decimal,
        progressRatio: Double,
        idealPaceRatio: Double,
        status: BudgetPaceStatus
    ) {
        self.category = category
        self.budgetItem = budgetItem
        self.baseLimit = baseLimit
        self.rolloverAmount = rolloverAmount
        self.effectiveLimit = effectiveLimit
        self.spent = spent
        self.remaining = remaining
        self.progressRatio = progressRatio
        self.idealPaceRatio = idealPaceRatio
        self.status = status
    }
}
