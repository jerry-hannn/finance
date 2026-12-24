import Foundation

/// High-level budget groups inspired by Monarch Money's flexible budgeting structure.
public enum CategoryGroup: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case essentials = "Essentials"
    case lifestyle = "Food & Dining"
    case personal = "Personal & Health"
    case travel = "Travel & Dates"
    case income = "Income"
    case transfers = "Transfers"

    public var id: String { rawValue }
}

/// Spending or income category using native SF Symbol icons and restrained tint colors.
public struct FinanceCategory: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var iconName: String
    public var colorHex: String
    public var group: CategoryGroup
    public var isIncome: Bool
    public var isExcludedFromBudget: Bool
    public var defaultSplitMode: SplitMode?

    public init(
        id: UUID = UUID(),
        name: String,
        iconName: String,
        colorHex: String,
        group: CategoryGroup,
        isIncome: Bool = false,
        isExcludedFromBudget: Bool = false,
        defaultSplitMode: SplitMode? = nil
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.colorHex = colorHex
        self.group = group
        self.isIncome = isIncome
        self.isExcludedFromBudget = isExcludedFromBudget
        self.defaultSplitMode = defaultSplitMode
    }
}

public enum DefaultCategories {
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
    public static let investmentsId = UUID(uuidString: "11111111-1111-1111-1111-111111111016")!
    public static let creditCardPaymentId = UUID(uuidString: "11111111-1111-1111-1111-111111111017")!
    public static let otherId = UUID(uuidString: "11111111-1111-1111-1111-111111111018")!
    public static let entertainmentId = UUID(uuidString: "11111111-1111-1111-1111-111111111019")!

    public static let availableSymbolIcons: [String] = [
        "house.fill", "bolt.fill", "cart.fill", "fork.knife",
        "cup.and.saucer.fill", "wineglass.fill", "repeat", "tram.fill",
        "bag.fill", "figure.run", "airplane", "sofa.fill",
        "pawprint.fill", "music.note", "ticket.fill", "gift.fill",
        "book.fill", "car.fill", "heart.fill", "tag.fill",
        "chart.line.uptrend.xyaxis", "creditcard.fill"
    ]

    public static let all: [FinanceCategory] = [
        FinanceCategory(id: rentId, name: "Rent & Housing", iconName: "house.fill", colorHex: "#60A5FA", group: .essentials, defaultSplitMode: .incomeProportional),
        FinanceCategory(id: utilitiesId, name: "Utilities & Internet", iconName: "bolt.fill", colorHex: "#38BDF8", group: .essentials, defaultSplitMode: .even),
        FinanceCategory(id: groceriesId, name: "Groceries", iconName: "cart.fill", colorHex: "#34D399", group: .essentials, defaultSplitMode: .even),
        FinanceCategory(id: diningId, name: "Dining Out", iconName: "fork.knife", colorHex: "#F87171", group: .lifestyle, defaultSplitMode: .even),
        FinanceCategory(id: coffeeId, name: "Coffee & Cafes", iconName: "cup.and.saucer.fill", colorHex: "#FBBF24", group: .lifestyle, defaultSplitMode: .personal),
        FinanceCategory(id: dateNightId, name: "Date Nights", iconName: "wineglass.fill", colorHex: "#F472B6", group: .travel, defaultSplitMode: .even),
        FinanceCategory(id: entertainmentId, name: "Entertainment", iconName: "ticket.fill", colorHex: "#C084FC", group: .travel, defaultSplitMode: .even),
        FinanceCategory(id: subscriptionsId, name: "Subscriptions", iconName: "repeat", colorHex: "#A78BFA", group: .essentials, defaultSplitMode: .even),
        FinanceCategory(id: transitId, name: "Transit & Rides", iconName: "tram.fill", colorHex: "#818CF8", group: .essentials, defaultSplitMode: .personal),
        FinanceCategory(id: shoppingId, name: "Shopping", iconName: "bag.fill", colorHex: "#FB923C", group: .personal, defaultSplitMode: .personal),
        FinanceCategory(id: wellnessId, name: "Fitness & Health", iconName: "figure.run", colorHex: "#2DD4BF", group: .personal, defaultSplitMode: .personal),
        FinanceCategory(id: travelId, name: "Travel", iconName: "airplane", colorHex: "#93C5FD", group: .travel, defaultSplitMode: .even),
        FinanceCategory(id: homeId, name: "Home & Goods", iconName: "sofa.fill", colorHex: "#A3E635", group: .essentials, defaultSplitMode: .even),
        FinanceCategory(id: otherId, name: "Other", iconName: "tag.fill", colorHex: "#A1A1AA", group: .personal, defaultSplitMode: .personal),
        FinanceCategory(id: paycheckId, name: "Paycheck", iconName: "arrow.down.circle.fill", colorHex: "#34D399", group: .income, isIncome: true, isExcludedFromBudget: true),
        FinanceCategory(id: sideHustleId, name: "Bonus & Other", iconName: "briefcase.fill", colorHex: "#4ADE80", group: .income, isIncome: true, isExcludedFromBudget: true),
        FinanceCategory(id: investmentsId, name: "Investments", iconName: "chart.line.uptrend.xyaxis", colorHex: "#38BDF8", group: .transfers, isExcludedFromBudget: true),
        FinanceCategory(id: creditCardPaymentId, name: "Credit Card Payment", iconName: "creditcard.fill", colorHex: "#9CA3AF", group: .transfers, isExcludedFromBudget: true),
        FinanceCategory(id: transferId, name: "Transfer", iconName: "arrow.left.arrow.right", colorHex: "#9CA3AF", group: .transfers, isExcludedFromBudget: true)
    ]
}
