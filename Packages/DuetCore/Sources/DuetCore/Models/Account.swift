import Foundation

/// High-level account types mirroring Monarch Money and Copilot Money.
public enum AccountType: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case checking
    case savings
    case creditCard
    case investment
    case retirement
    case crypto
    case property
    case loan
    case cash

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .checking: return "Checking"
        case .savings: return "Savings"
        case .creditCard: return "Credit Card"
        case .investment: return "Brokerage"
        case .retirement: return "Retirement"
        case .crypto: return "Crypto"
        case .property: return "Property"
        case .loan: return "Loan"
        case .cash: return "Cash"
        }
    }

    public var iconName: String {
        switch self {
        case .checking: return "building.columns"
        case .savings: return "banknote"
        case .creditCard: return "creditcard"
        case .investment: return "chart.line.uptrend.xyaxis"
        case .retirement: return "shield.lefthalf.filled"
        case .crypto: return "bitcoinsign.circle"
        case .property: return "house"
        case .loan: return "doc.text"
        case .cash: return "dollarsign.circle"
        }
    }

    public var isLiability: Bool {
        switch self {
        case .creditCard, .loan: return true
        default: return false
        }
    }

    public var isInvestmentType: Bool {
        switch self {
        case .investment, .retirement, .crypto: return true
        default: return false
        }
    }
}

/// Ownership model supporting independent finances, joint accounts, or hybrid couples.
public enum AccountOwnership: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case partnerA
    case partnerB
    case joint

    public var id: String { rawValue }

    public func displayName(for profile: CoupleProfile) -> String {
        switch self {
        case .partnerA: return profile.partnerA.name
        case .partnerB: return profile.partnerB.name
        case .joint: return "Joint"
        }
    }

    public func matches(lens: HouseholdLens) -> Bool {
        switch lens {
        case .ours: return true
        case .partnerA: return self == .partnerA || self == .joint
        case .partnerB: return self == .partnerB || self == .joint
        }
    }
}

/// Historical balance point used for Net Worth & Account timeline charts.
public struct BalanceSnapshot: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var balance: Decimal

    public init(id: UUID = UUID(), date: Date, balance: Decimal) {
        self.id = id
        self.date = date
        self.balance = balance
    }
}

/// Asset classes for Investment Portfolio allocation charts.
public enum AssetClass: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case usEquity = "US Equities"
    case intlEquity = "International"
    case bonds = "Fixed Income"
    case crypto = "Crypto"
    case cash = "Cash & Treasury"
    case realEstate = "Real Estate"

    public var id: String { rawValue }

    public var colorHex: String {
        switch self {
        case .usEquity: return "#34D399"
        case .intlEquity: return "#60A5FA"
        case .bonds: return "#A78BFA"
        case .crypto: return "#FBBF24"
        case .cash: return "#9CA3AF"
        case .realEstate: return "#F87171"
        }
    }
}

/// Individual security or crypto holding inside an investment account.
public struct InvestmentHolding: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var accountId: UUID
    public var symbol: String
    public var name: String
    public var assetClass: AssetClass
    public var shares: Decimal
    public var averageCostBasis: Decimal
    public var currentPrice: Decimal
    public var lastUpdated: Date
    /// Stable external holding key (e.g. Plaid `accountId:securityId`) for idempotent sync; nil for manual holdings.
    public var externalId: String?
    /// False when a brokerage (typically workplace 401k plans) does not report cost basis via Plaid.
    public var hasCostBasis: Bool

    public init(
        id: UUID = UUID(),
        accountId: UUID,
        symbol: String,
        name: String,
        assetClass: AssetClass,
        shares: Decimal,
        averageCostBasis: Decimal,
        currentPrice: Decimal,
        lastUpdated: Date = Date(),
        externalId: String? = nil,
        hasCostBasis: Bool = true
    ) {
        self.id = id
        self.accountId = accountId
        self.symbol = symbol.uppercased()
        self.name = name
        self.assetClass = assetClass
        self.shares = max(0, shares)
        self.averageCostBasis = max(0, averageCostBasis)
        self.currentPrice = max(0, currentPrice)
        self.lastUpdated = lastUpdated
        self.externalId = externalId
        self.hasCostBasis = hasCostBasis
    }

    private enum CodingKeys: String, CodingKey {
        case id, accountId, symbol, name, assetClass, shares, averageCostBasis, currentPrice, lastUpdated, externalId, hasCostBasis
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.accountId = try c.decode(UUID.self, forKey: .accountId)
        self.symbol = try c.decode(String.self, forKey: .symbol)
        self.name = try c.decode(String.self, forKey: .name)
        self.assetClass = try c.decode(AssetClass.self, forKey: .assetClass)
        self.shares = try c.decode(Decimal.self, forKey: .shares)
        self.averageCostBasis = try c.decode(Decimal.self, forKey: .averageCostBasis)
        self.currentPrice = try c.decode(Decimal.self, forKey: .currentPrice)
        self.lastUpdated = try c.decode(Date.self, forKey: .lastUpdated)
        self.externalId = try c.decodeIfPresent(String.self, forKey: .externalId)
        self.hasCostBasis = try c.decodeIfPresent(Bool.self, forKey: .hasCostBasis) ?? true
    }

    public var marketValue: Decimal {
        shares * currentPrice
    }

    public var totalCost: Decimal {
        hasCostBasis ? shares * averageCostBasis : 0
    }

    public var unrealizedGain: Decimal {
        hasCostBasis ? marketValue - totalCost : 0
    }

    public var unrealizedReturnPercent: Double {
        guard hasCostBasis, totalCost > 0 else { return 0 }
        let gain = NSDecimalNumber(decimal: unrealizedGain).doubleValue
        let cost = NSDecimalNumber(decimal: totalCost).doubleValue
        return (gain / cost) * 100.0
    }
}

/// Manual or Plaid-synced financial account.
public struct Account: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var institution: String
    public var type: AccountType
    public var ownership: AccountOwnership
    /// Positive value representing current asset value OR current debt owed (for credit cards & loans).
    public var balance: Decimal
    public var creditLimit: Decimal?
    public var apr: Double?
    public var mask: String?
    public var isHidden: Bool
    public var isManual: Bool
    public var externalProviderId: String?
    public var plaidItemId: String?
    public var lastSyncedAt: Date
    public var balanceHistory: [BalanceSnapshot]

    public init(
        id: UUID = UUID(),
        name: String,
        institution: String,
        type: AccountType,
        ownership: AccountOwnership,
        balance: Decimal,
        creditLimit: Decimal? = nil,
        apr: Double? = nil,
        mask: String? = nil,
        isHidden: Bool = false,
        isManual: Bool = true,
        externalProviderId: String? = nil,
        plaidItemId: String? = nil,
        lastSyncedAt: Date = Date(),
        balanceHistory: [BalanceSnapshot] = []
    ) {
        self.id = id
        self.name = name
        self.institution = institution
        self.type = type
        self.ownership = ownership
        self.balance = balance
        self.creditLimit = creditLimit
        self.apr = apr
        self.mask = mask
        self.isHidden = isHidden
        self.isManual = isManual
        self.externalProviderId = externalProviderId
        self.plaidItemId = plaidItemId
        self.lastSyncedAt = lastSyncedAt
        self.balanceHistory = balanceHistory.isEmpty
            ? [BalanceSnapshot(date: lastSyncedAt, balance: balance)]
            : balanceHistory.sorted { $0.date < $1.date }
    }

    /// Signed contribution to net worth: positive for assets, negative for liabilities.
    public var netWorthContribution: Decimal {
        type.isLiability ? -abs(balance) : balance
    }

    /// Contribution to net worth when filtered by a specific HouseholdLens.
    /// Joint accounts contribute 50% to each individual partner's personal net worth lens.
    public func netWorthContribution(for lens: HouseholdLens) -> Decimal {
        switch lens {
        case .ours:
            return netWorthContribution
        case .partnerA:
            switch ownership {
            case .partnerA: return netWorthContribution
            case .joint: return netWorthContribution / 2
            case .partnerB: return 0
            }
        case .partnerB:
            switch ownership {
            case .partnerB: return netWorthContribution
            case .joint: return netWorthContribution / 2
            case .partnerA: return 0
            }
        }
    }

    /// Credit utilization ratio (0.0...1.0+) for credit card accounts.
    public var creditUtilization: Double? {
        guard type == .creditCard, let limit = creditLimit, limit > 0 else { return nil }
        let bal = NSDecimalNumber(decimal: max(0, balance)).doubleValue
        let lim = NSDecimalNumber(decimal: limit).doubleValue
        return bal / lim
    }
}
