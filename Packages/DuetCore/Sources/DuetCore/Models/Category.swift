import Foundation

/// High-level budget groups inspired by Monarch Money's flexible budgeting structure.
public enum CategoryGroup: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case essentials = "Fixed & Essentials"
    case lifestyle = "Food & Fun"
    case personal = "Self & Wellness"
    case travel = "Travel & Dates"
    case income = "Income"
    case transfers = "Transfers & Settlements"

    public var id: String { rawValue }
}

/// Emoji-forward spending or income category with Copilot-style color coding and rollover support.
public struct FinanceCategory: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var emoji: String
    public var colorHex: String
    public var group: CategoryGroup
    public var isIncome: Bool
    public var isExcludedFromBudget: Bool
    public var defaultSplitMode: SplitMode?

    public init(
        id: UUID = UUID(),
        name: String,
        emoji: String,
        colorHex: String,
        group: CategoryGroup,
        isIncome: Bool = false,
        isExcludedFromBudget: Bool = false,
        defaultSplitMode: SplitMode? = nil
    ) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.colorHex = colorHex
        self.group = group
        self.isIncome = isIncome
        self.isExcludedFromBudget = isExcludedFromBudget
        self.defaultSplitMode = defaultSplitMode
    }
}

public enum DefaultCategories {
    // Deterministic UUIDs so demo data, tests, and default budgets can link cleanly.
    public static let rentId = UUID(uuidString: "11111111-1111-1111-1111-111111111001")!
    public static let utilitiesId = UUID(uuidString: "11111111-1111-1111-1111-111111111002")!
    public static let groceriesId = UUID(uuidString: "11111111-1111-1111-1111-111111111003")!
    public static let diningId = UUID(uuidString: "11111111-1111-1111-1111-111111111004")!
    public static let coffeeId = UUID(uuidString: "11111111-1111-1111-1111-111111111005")!
    public static let dateNightId = UUID(uuidString: "11111111-1111-1111-1111-111111111006")!
    public static let subscriptionsId = UUID(uuidString: "11111111-1111-1111-1111-111111111007")!
    public static let transitId = UUID(uuidString: "11111111-1111-1111-1111-111111111008")!
    public static let shoppingId = UUID(uuidString: "11111111-1111-1111-1111-111111111009")!
    public static let wellnessId = UUID(uuidString: "11111111-1111-1111-1111-111111111010")!
    public static let travelId = UUID(uuidString: "11111111-1111-1111-1111-111111111011")!
    public static let homeId = UUID(uuidString: "11111111-1111-1111-1111-111111111012")!
    public static let paycheckId = UUID(uuidString: "11111111-1111-1111-1111-111111111013")!
    public static let sideHustleId = UUID(uuidString: "11111111-1111-1111-1111-111111111014")!
    public static let transferId = UUID(uuidString: "11111111-1111-1111-1111-111111111015")!

    public static let all: [FinanceCategory] = [
        FinanceCategory(id: rentId, name: "Rent & Housing", emoji: "🏠", colorHex: "#4CC9F0", group: .essentials, defaultSplitMode: .incomeProportional),
        FinanceCategory(id: utilitiesId, name: "Utilities & Wi-Fi", emoji: "⚡️", colorHex: "#38BDF8", group: .essentials, defaultSplitMode: .even),
        FinanceCategory(id: groceriesId, name: "Groceries", emoji: "🥑", colorHex: "#34F5C5", group: .essentials, defaultSplitMode: .even),
        FinanceCategory(id: diningId, name: "Dining & Takeout", emoji: "🍜", colorHex: "#FF6B8B", group: .lifestyle, defaultSplitMode: .even),
        FinanceCategory(id: coffeeId, name: "Matcha & Coffee", emoji: "🧋", colorHex: "#FFD166", group: .lifestyle, defaultSplitMode: .personal),
        FinanceCategory(id: dateNightId, name: "Date Nights", emoji: "🥂", colorHex: "#F472B6", group: .travel, defaultSplitMode: .even),
        FinanceCategory(id: subscriptionsId, name: "Subscriptions", emoji: "🎧", colorHex: "#B58CFF", group: .essentials, defaultSplitMode: .even),
        FinanceCategory(id: transitId, name: "Transit & Rides", emoji: "🚇", colorHex: "#60A5FA", group: .essentials, defaultSplitMode: .personal),
        FinanceCategory(id: shoppingId, name: "Fits & Shopping", emoji: "🛍️", colorHex: "#FB923C", group: .personal, defaultSplitMode: .personal),
        FinanceCategory(id: wellnessId, name: "Gym & Glow", emoji: "🧘", colorHex: "#2DD4BF", group: .personal, defaultSplitMode: .personal),
        FinanceCategory(id: travelId, name: "Trips & Getaways", emoji: "✈️", colorHex: "#818CF8", group: .travel, defaultSplitMode: .even),
        FinanceCategory(id: homeId, name: "Home & Decor", emoji: "🪴", colorHex: "#A3E635", group: .essentials, defaultSplitMode: .even),
        FinanceCategory(id: paycheckId, name: "Paycheck", emoji: "💸", colorHex: "#34F5C5", group: .income, isIncome: true, isExcludedFromBudget: true),
        FinanceCategory(id: sideHustleId, name: "Freelance & Bonus", emoji: "🚀", colorHex: "#4ADE80", group: .income, isIncome: true, isExcludedFromBudget: true),
        FinanceCategory(id: transferId, name: "Transfer & Settle", emoji: "🔄", colorHex: "#94A3B8", group: .transfers, isExcludedFromBudget: true)
    ]
}
