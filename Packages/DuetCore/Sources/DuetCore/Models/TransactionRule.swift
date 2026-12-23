import Foundation

/// Matching strategy for merchant rules (inspired by Monarch Money Rules + Duet Auto-Split).
public enum RuleMatchType: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case contains
    case exact
    case startsWith

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .contains: return "Contains"
        case .exact: return "Exact Match"
        case .startsWith: return "Starts With"
        }
    }
}

/// Automated rule that assigns a category, split mode, rename, or tag to matching transactions.
public struct TransactionRule: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var merchantPattern: String
    public var matchType: RuleMatchType
    public var assignCategoryId: UUID?
    public var assignSplitMode: SplitMode?
    public var assignPartnerAPercentage: Double?
    public var renameMerchantTo: String?
    public var addTags: [String]
    public var autoMarkReviewed: Bool
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        merchantPattern: String,
        matchType: RuleMatchType = .contains,
        assignCategoryId: UUID? = nil,
        assignSplitMode: SplitMode? = nil,
        assignPartnerAPercentage: Double? = nil,
        renameMerchantTo: String? = nil,
        addTags: [String] = [],
        autoMarkReviewed: Bool = false,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.merchantPattern = merchantPattern
        self.matchType = matchType
        self.assignCategoryId = assignCategoryId
        self.assignSplitMode = assignSplitMode
        self.assignPartnerAPercentage = assignPartnerAPercentage
        self.renameMerchantTo = renameMerchantTo
        self.addTags = addTags
        self.autoMarkReviewed = autoMarkReviewed
        self.isEnabled = isEnabled
    }
}
