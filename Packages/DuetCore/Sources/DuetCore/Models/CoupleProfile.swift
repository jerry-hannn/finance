import Foundation

/// Identifies which partner in the couple a value belongs to.
public enum PartnerRole: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case partnerA
    case partnerB

    public var id: String { rawValue }
}

/// View lens allowing the entire app to pivot between combined household ("Ours")
/// and each individual partner.
public enum HouseholdLens: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case ours
    case partnerA
    case partnerB

    public var id: String { rawValue }

    public func displayName(for profile: CoupleProfile) -> String {
        switch self {
        case .ours: return "Ours"
        case .partnerA: return profile.partnerA.name
        case .partnerB: return profile.partnerB.name
        }
    }
}

/// Represents one partner in a Duet household.
public struct Partner: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var role: PartnerRole
    public var name: String
    /// Short 1-2 character monogram shown in partner badges (derived from name if omitted).
    public var initials: String
    public var accentHex: String
    public var monthlyNetIncome: Decimal
    public var venmoHandle: String?

    public init(
        id: UUID = UUID(),
        role: PartnerRole,
        name: String,
        initials: String? = nil,
        accentHex: String,
        monthlyNetIncome: Decimal,
        venmoHandle: String? = nil
    ) {
        self.id = id
        self.role = role
        self.name = name
        let fallback = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).uppercased()
        let cleaned = initials?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        self.initials = cleaned.isEmpty ? (fallback.isEmpty ? "P" : fallback) : String(cleaned.prefix(2))
        self.accentHex = accentHex
        self.monthlyNetIncome = max(0, monthlyNetIncome)
        self.venmoHandle = venmoHandle
    }
}

/// Household configuration for the couple, including income-proportional Fair Split ratios.
public struct CoupleProfile: Codable, Hashable, Sendable {
    public var householdName: String
    public var partnerA: Partner
    public var partnerB: Partner
    public var defaultSplitMode: SplitMode
    public var currencyCode: String
    public var monthlyMoneyDateDay: Int
    public var activeUserRole: PartnerRole
    public var hasCompletedOnboarding: Bool

    public init(
        householdName: String = "Alex & Maya",
        partnerA: Partner = Partner(
            role: .partnerA,
            name: "Alex",
            initials: "A",
            accentHex: "#34D399",
            monthlyNetIncome: 5800,
            venmoHandle: "@alex-k"
        ),
        partnerB: Partner = Partner(
            role: .partnerB,
            name: "Maya",
            initials: "M",
            accentHex: "#A78BFA",
            monthlyNetIncome: 4200,
            venmoHandle: "@maya-lin"
        ),
        defaultSplitMode: SplitMode = .incomeProportional,
        currencyCode: String = "USD",
        monthlyMoneyDateDay: Int = 1,
        activeUserRole: PartnerRole = .partnerA,
        hasCompletedOnboarding: Bool = true
    ) {
        self.householdName = householdName
        self.partnerA = partnerA
        self.partnerB = partnerB
        self.defaultSplitMode = defaultSplitMode
        self.currencyCode = currencyCode
        self.monthlyMoneyDateDay = min(max(monthlyMoneyDateDay, 1), 28)
        self.activeUserRole = activeUserRole
        self.hasCompletedOnboarding = hasCompletedOnboarding
    }

    public func partner(for role: PartnerRole) -> Partner {
        switch role {
        case .partnerA: return partnerA
        case .partnerB: return partnerB
        }
    }

    public func otherRole(from role: PartnerRole) -> PartnerRole {
        role == .partnerA ? .partnerB : .partnerA
    }

    /// Partner A's share (0.0...1.0) under Income-Proportional ("Fair Split") mode.
    /// Falls back to 0.50 if combined income is zero.
    public var partnerAIncomeRatio: Double {
        let total = partnerA.monthlyNetIncome + partnerB.monthlyNetIncome
        guard total > 0 else { return 0.5 }
        let ratio = NSDecimalNumber(decimal: partnerA.monthlyNetIncome).doubleValue
            / NSDecimalNumber(decimal: total).doubleValue
        return min(max(ratio, 0.0), 1.0)
    }

    /// Partner B's share (0.0...1.0) under Income-Proportional ("Fair Split") mode.
    public var partnerBIncomeRatio: Double {
        1.0 - partnerAIncomeRatio
    }

    public var combinedMonthlyIncome: Decimal {
        partnerA.monthlyNetIncome + partnerB.monthlyNetIncome
    }
}
