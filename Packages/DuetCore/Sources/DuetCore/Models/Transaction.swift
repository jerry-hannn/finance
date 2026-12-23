import Foundation

/// Transaction direction/classification.
public enum TransactionKind: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case expense
    case income
    case transfer

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .expense: return "Expense"
        case .income: return "Income"
        case .transfer: return "Transfer"
        }
    }
}

/// First-class splitting modes designed specifically for modern couples.
public enum SplitMode: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    /// 100% owned by the paying partner (not shared).
    case personal
    /// 50/50 split between partners.
    case even
    /// Automatically prorated by each partner's monthly take-home income ("Fair Split").
    case incomeProportional
    /// Custom percentage slider (e.g. 65% / 35%).
    case customPercentage
    /// Exact dollar share specified for each partner.
    case exactAmounts
    /// Line-by-line receipt splitting with automatic tax & tip proration.
    case itemizedReceipt
    /// Payer treats the partner — shared experience, $0 debt owed.
    case treat
    /// Payer fronted 100% for the other partner (full reimbursement IOU).
    case paidForPartner

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .personal: return "Solo"
        case .even: return "50 / 50"
        case .incomeProportional: return "Fair Split"
        case .customPercentage: return "Custom %"
        case .exactAmounts: return "Exact $"
        case .itemizedReceipt: return "Itemized"
        case .treat: return "On Me"
        case .paidForPartner: return "100% IOU"
        }
    }

    public var shortBadge: String {
        switch self {
        case .personal: return "Solo"
        case .even: return "50/50"
        case .incomeProportional: return "Fair"
        case .customPercentage: return "Custom %"
        case .exactAmounts: return "Exact"
        case .itemizedReceipt: return "Itemized"
        case .treat: return "Treat"
        case .paidForPartner: return "IOU"
        }
    }

    public var iconName: String {
        switch self {
        case .personal: return "person"
        case .even: return "equal"
        case .incomeProportional: return "percent"
        case .customPercentage: return "slider.horizontal.3"
        case .exactAmounts: return "number"
        case .itemizedReceipt: return "list.bullet.rectangle"
        case .treat: return "gift"
        case .paidForPartner: return "arrow.uturn.right"
        }
    }

    public var isSharedExperience: Bool {
        self != .personal
    }
}

/// Assignment for an individual receipt line item.
public enum ItemAssignment: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case sharedEven
    case sharedFair
    case partnerA
    case partnerB

    public var id: String { rawValue }

    public func displayName(for profile: CoupleProfile) -> String {
        switch self {
        case .sharedEven: return "50/50"
        case .sharedFair: return "Fair"
        case .partnerA: return profile.partnerA.name
        case .partnerB: return profile.partnerB.name
        }
    }
}

/// Single line item on a grocery, Target, Costco, or restaurant receipt.
public struct ReceiptLineItem: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var amount: Decimal
    public var assignment: ItemAssignment

    public init(
        id: UUID = UUID(),
        name: String,
        amount: Decimal,
        assignment: ItemAssignment = .sharedEven
    ) {
        self.id = id
        self.name = name
        self.amount = max(0, amount)
        self.assignment = assignment
    }
}

/// Full split configuration embedded on every expense transaction.
public struct SplitConfiguration: Codable, Hashable, Sendable {
    public var mode: SplitMode
    /// Percentage (0...100) owed by Partner A when `mode == .customPercentage`.
    public var partnerAPercentage: Double
    /// Exact dollar share owed by Partner A when `mode == .exactAmounts`.
    public var partnerAExactAmount: Decimal
    /// Exact dollar share owed by Partner B when `mode == .exactAmounts`.
    public var partnerBExactAmount: Decimal
    /// Line items when `mode == .itemizedReceipt`.
    public var lineItems: [ReceiptLineItem]
    /// Tax amount auto-prorated proportionally across partners on itemized receipts.
    public var receiptTax: Decimal
    /// Tip amount auto-prorated proportionally across partners on itemized receipts.
    public var receiptTip: Decimal
    /// Whether this transaction has been marked settled (or covered by a settlement).
    public var isSettled: Bool

    public init(
        mode: SplitMode = .personal,
        partnerAPercentage: Double = 50.0,
        partnerAExactAmount: Decimal = 0,
        partnerBExactAmount: Decimal = 0,
        lineItems: [ReceiptLineItem] = [],
        receiptTax: Decimal = 0,
        receiptTip: Decimal = 0,
        isSettled: Bool = false
    ) {
        self.mode = mode
        self.partnerAPercentage = min(max(partnerAPercentage, 0), 100)
        self.partnerAExactAmount = max(0, partnerAExactAmount)
        self.partnerBExactAmount = max(0, partnerBExactAmount)
        self.lineItems = lineItems
        self.receiptTax = max(0, receiptTax)
        self.receiptTip = max(0, receiptTip)
        self.isSettled = isSettled
    }

    public static let personal = SplitConfiguration(mode: .personal)
    public static let even = SplitConfiguration(mode: .even)
    public static let fair = SplitConfiguration(mode: .incomeProportional)
    public static let treat = SplitConfiguration(mode: .treat)
    public static let paidForPartner = SplitConfiguration(mode: .paidForPartner)
}

/// Collaborative note or quick tag left by a partner on a transaction.
public struct PartnerReaction: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var partner: PartnerRole
    public var iconName: String
    public var comment: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        partner: PartnerRole,
        iconName: String = "bubble.left.fill",
        comment: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.partner = partner
        self.iconName = iconName
        self.comment = comment
        self.createdAt = createdAt
    }
}

/// Core financial transaction supporting Copilot-style review and Duet's native couple splitting.
public struct Transaction: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var merchant: String
    /// Always stored as a positive magnitude; `kind` determines direction.
    public var amount: Decimal
    public var kind: TransactionKind
    public var categoryId: UUID
    public var accountId: UUID
    public var paidBy: PartnerRole
    public var split: SplitConfiguration
    public var isReviewed: Bool
    public var isRecurring: Bool
    public var tags: [String]
    public var notes: String
    public var reactions: [PartnerReaction]
    public var updatedAt: Date
    public var externalId: String?
    public var pendingExternalId: String?
    public var isPending: Bool

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        merchant: String,
        amount: Decimal,
        kind: TransactionKind = .expense,
        categoryId: UUID,
        accountId: UUID,
        paidBy: PartnerRole,
        split: SplitConfiguration = .personal,
        isReviewed: Bool = false,
        isRecurring: Bool = false,
        tags: [String] = [],
        notes: String = "",
        reactions: [PartnerReaction] = [],
        updatedAt: Date = Date(),
        externalId: String? = nil,
        pendingExternalId: String? = nil,
        isPending: Bool = false
    ) {
        self.id = id
        self.date = date
        self.merchant = merchant
        self.amount = abs(amount)
        self.kind = kind
        self.categoryId = categoryId
        self.accountId = accountId
        self.paidBy = paidBy
        self.split = split
        self.isReviewed = isReviewed
        self.isRecurring = isRecurring
        self.tags = tags
        self.notes = notes
        self.reactions = reactions
        self.updatedAt = updatedAt
        self.externalId = externalId
        self.pendingExternalId = pendingExternalId
        self.isPending = isPending
    }

    private enum CodingKeys: String, CodingKey {
        case id, date, merchant, amount, kind, categoryId, accountId, paidBy, split
        case isReviewed, isRecurring, tags, notes, reactions, updatedAt
        case externalId, pendingExternalId, isPending
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.date = try c.decode(Date.self, forKey: .date)
        self.merchant = try c.decode(String.self, forKey: .merchant)
        self.amount = abs(try c.decode(Decimal.self, forKey: .amount))
        self.kind = try c.decode(TransactionKind.self, forKey: .kind)
        self.categoryId = try c.decode(UUID.self, forKey: .categoryId)
        self.accountId = try c.decode(UUID.self, forKey: .accountId)
        self.paidBy = try c.decode(PartnerRole.self, forKey: .paidBy)
        self.split = try c.decode(SplitConfiguration.self, forKey: .split)
        self.isReviewed = try c.decodeIfPresent(Bool.self, forKey: .isReviewed) ?? false
        self.isRecurring = try c.decodeIfPresent(Bool.self, forKey: .isRecurring) ?? false
        self.tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        self.reactions = try c.decodeIfPresent([PartnerReaction].self, forKey: .reactions) ?? []
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? self.date
        self.externalId = try c.decodeIfPresent(String.self, forKey: .externalId)
        self.pendingExternalId = try c.decodeIfPresent(String.self, forKey: .pendingExternalId)
        self.isPending = try c.decodeIfPresent(Bool.self, forKey: .isPending) ?? false
    }
}
