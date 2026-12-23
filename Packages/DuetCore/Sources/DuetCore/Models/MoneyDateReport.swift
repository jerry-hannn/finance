import Foundation

/// A single clear, non-judgmental insight card shown on Dashboard & Monthly Review.
public struct MoneyInsight: Identifiable, Equatable, Sendable {
    public enum Tone: String, Codable, Sendable {
        case positive
        case neutral
        case caution
    }

    public var id: String
    public var iconName: String
    public var title: String
    public var detail: String
    public var tone: Tone

    public init(id: String = UUID().uuidString, iconName: String, title: String, detail: String, tone: Tone) {
        self.id = id
        self.iconName = iconName
        self.title = title
        self.detail = detail
        self.tone = tone
    }
}

/// Interactive monthly "Money Date" review report for couples.
public struct MoneyDateReport: Equatable, Sendable {
    public let month: MonthKey
    /// 0...100 composite Couple Sync Score.
    public let vibeScore: Int
    public let vibeTitle: String
    public let vibeSubtitle: String
    public let totalIncome: Decimal
    public let totalSpending: Decimal
    public let netSaved: Decimal
    public let savingsRatePercent: Double
    public let netWorthEnd: Decimal
    public let netWorthDelta: Decimal
    public let sharedSpendTotal: Decimal
    public let topCategory: FinanceCategory?
    public let topCategoryAmount: Decimal
    public let biggestSplurge: Transaction?
    public let noSpendDays: Int
    public let treatsGiven: Int
    public let balanceSummary: CoupleBalanceSummary
    public let insights: [MoneyInsight]
    public let suggestedMoneyDatePrompt: String

    public init(
        month: MonthKey,
        vibeScore: Int,
        vibeTitle: String,
        vibeSubtitle: String,
        totalIncome: Decimal,
        totalSpending: Decimal,
        netSaved: Decimal,
        savingsRatePercent: Double,
        netWorthEnd: Decimal,
        netWorthDelta: Decimal,
        sharedSpendTotal: Decimal,
        topCategory: FinanceCategory?,
        topCategoryAmount: Decimal,
        biggestSplurge: Transaction?,
        noSpendDays: Int,
        treatsGiven: Int,
        balanceSummary: CoupleBalanceSummary,
        insights: [MoneyInsight],
        suggestedMoneyDatePrompt: String
    ) {
        self.month = month
        self.vibeScore = vibeScore
        self.vibeTitle = vibeTitle
        self.vibeSubtitle = vibeSubtitle
        self.totalIncome = totalIncome
        self.totalSpending = totalSpending
        self.netSaved = netSaved
        self.savingsRatePercent = savingsRatePercent
        self.netWorthEnd = netWorthEnd
        self.netWorthDelta = netWorthDelta
        self.sharedSpendTotal = sharedSpendTotal
        self.topCategory = topCategory
        self.topCategoryAmount = topCategoryAmount
        self.biggestSplurge = biggestSplurge
        self.noSpendDays = noSpendDays
        self.treatsGiven = treatsGiven
        self.balanceSummary = balanceSummary
        self.insights = insights
        self.suggestedMoneyDatePrompt = suggestedMoneyDatePrompt
    }
}
