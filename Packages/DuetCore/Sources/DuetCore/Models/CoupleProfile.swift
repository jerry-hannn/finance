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
    /// When true, Partner A's Solo expense details (merchant, notes, category, tags) are masked on Partner B's phone.
    public var hidePartnerASoloDetails: Bool
    /// When true, Partner B's Solo expense details (merchant, notes, category, tags) are masked on Partner A's phone.
    public var hidePartnerBSoloDetails: Bool
    /// Optional inclusive start calendar day ("yyyy-MM-dd", e.g. "2026-12-01") for tracking & splitting.
    /// Transactions dated before this day are excluded from Swipe-to-Sort, Split balances, and future Plaid imports.
    public var trackingStartDay: String?
    /// Last-write-wins timestamp for `trackingStartDay` so concurrent edits on the other phone never overwrite it.
    public var trackingStartDayUpdatedAt: Date?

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
        hasCompletedOnboarding: Bool = true,
        hidePartnerASoloDetails: Bool = false,
        hidePartnerBSoloDetails: Bool = false,
        trackingStartDay: String? = nil,
        trackingStartDayUpdatedAt: Date? = nil
    ) {
        self.householdName = householdName
        self.partnerA = partnerA
        self.partnerB = partnerB
        self.defaultSplitMode = defaultSplitMode
        self.currencyCode = currencyCode
        self.monthlyMoneyDateDay = min(max(monthlyMoneyDateDay, 1), 28)
        self.activeUserRole = activeUserRole
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.hidePartnerASoloDetails = hidePartnerASoloDetails
        self.hidePartnerBSoloDetails = hidePartnerBSoloDetails
        self.trackingStartDay = trackingStartDay
        self.trackingStartDayUpdatedAt = trackingStartDayUpdatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case householdName, partnerA, partnerB, defaultSplitMode
        case currencyCode, monthlyMoneyDateDay, activeUserRole, hasCompletedOnboarding
        case hidePartnerASoloDetails, hidePartnerBSoloDetails
        case trackingStartDay, trackingStartDayUpdatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.householdName = try c.decode(String.self, forKey: .householdName)
        self.partnerA = try c.decode(Partner.self, forKey: .partnerA)
        self.partnerB = try c.decode(Partner.self, forKey: .partnerB)
        self.defaultSplitMode = try c.decodeIfPresent(SplitMode.self, forKey: .defaultSplitMode) ?? .even
        self.currencyCode = try c.decodeIfPresent(String.self, forKey: .currencyCode) ?? "USD"
        self.monthlyMoneyDateDay = min(max(try c.decodeIfPresent(Int.self, forKey: .monthlyMoneyDateDay) ?? 1, 1), 28)
        self.activeUserRole = try c.decodeIfPresent(PartnerRole.self, forKey: .activeUserRole) ?? .partnerA
        self.hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? true
        self.hidePartnerASoloDetails = try c.decodeIfPresent(Bool.self, forKey: .hidePartnerASoloDetails) ?? false
        self.hidePartnerBSoloDetails = try c.decodeIfPresent(Bool.self, forKey: .hidePartnerBSoloDetails) ?? false
        self.trackingStartDay = try c.decodeIfPresent(String.self, forKey: .trackingStartDay)
        self.trackingStartDayUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .trackingStartDayUpdatedAt)
    }

    public var trackingStartDate: Date? {
        trackingStartDate(calendar: .current)
    }

    public func trackingStartDate(calendar: Calendar = .current) -> Date? {
        guard let trackingStartDay else { return nil }
        return DateHelpers.date(fromISODay: trackingStartDay, calendar: calendar)
    }

    public mutating func setTrackingStartDate(
        _ date: Date?,
        updatedAt: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.trackingStartDay = date.map { DateHelpers.isoDayString(for: $0, calendar: calendar) }
        self.trackingStartDayUpdatedAt = updatedAt
    }

    /// Returns true if a transaction date falls strictly before the household's tracking start day.
    public func isBeforeTrackingStart(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard let startDay = trackingStartDay, !startDay.isEmpty else { return false }
        return DateHelpers.isoDayString(for: date, calendar: calendar) < startDay
    }

    /// Returns true if an ISO calendar day string ("yyyy-MM-dd", e.g. from Plaid) falls strictly before the tracking start day.
    public func isISODayBeforeTrackingStart(_ isoDay: String) -> Bool {
        guard let startDay = trackingStartDay, !startDay.isEmpty else { return false }
        let normalized = String(isoDay.prefix(10))
        guard normalized.count == 10 else { return false }
        return normalized < startDay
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

    public func hidesSoloDetails(for role: PartnerRole) -> Bool {
        switch role {
        case .partnerA: return hidePartnerASoloDetails
        case .partnerB: return hidePartnerBSoloDetails
        }
    }

    public mutating func setHidesSoloDetails(_ hidden: Bool, for role: PartnerRole) {
        switch role {
        case .partnerA: hidePartnerASoloDetails = hidden
        case .partnerB: hidePartnerBSoloDetails = hidden
        }
    }

    /// Returns true when the transaction is a private Solo expense owned by the *other* partner
    /// who has enabled Solo Privacy Controls — masking merchant, notes, tags, category, and account on this phone.
    public func isTransactionMaskedForActiveViewer(_ tx: Transaction) -> Bool {
        guard tx.kind == .expense, tx.split.mode == .personal else { return false }
        guard tx.paidBy != activeUserRole else { return false }
        return hidesSoloDetails(for: tx.paidBy)
    }

    public func displayMerchant(for tx: Transaction) -> String {
        isTransactionMaskedForActiveViewer(tx) ? "Private Solo Expense" : tx.merchant
    }

    public func displayNotes(for tx: Transaction) -> String {
        isTransactionMaskedForActiveViewer(tx) ? "" : tx.notes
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
