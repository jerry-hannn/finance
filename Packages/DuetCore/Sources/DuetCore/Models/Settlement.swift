import Foundation

/// Payment rail used when partners settle their running tab.
public enum SettlementMethod: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case venmo = "Venmo"
    case appleCash = "Apple Cash"
    case zelle = "Zelle"
    case bankTransfer = "Bank Transfer"
    case cash = "Cash"

    public var id: String { rawValue }

    public var iconName: String {
        switch self {
        case .venmo: return "arrow.up.right.circle"
        case .appleCash: return "apple.logo"
        case .zelle: return "bolt.circle"
        case .bankTransfer: return "building.columns"
        case .cash: return "banknote"
        }
    }
}

/// Recorded payment from one partner to the other to reduce or clear their running split tab.
public struct Settlement: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var fromPartner: PartnerRole
    public var toPartner: PartnerRole
    public var amount: Decimal
    public var method: SettlementMethod
    public var note: String

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        fromPartner: PartnerRole,
        toPartner: PartnerRole,
        amount: Decimal,
        method: SettlementMethod = .venmo,
        note: String = ""
    ) {
        self.id = id
        self.date = date
        self.fromPartner = fromPartner
        self.toPartner = toPartner
        self.amount = abs(amount)
        self.method = method
        self.note = note
    }
}

/// Calculated share outcome for a single transaction.
public struct ComputedSplit: Equatable, Sendable {
    /// True economic cost borne by Partner A (used in Partner A's budget & cashflow).
    public let partnerAShare: Decimal
    /// True economic cost borne by Partner B (used in Partner B's budget & cashflow).
    public let partnerBShare: Decimal
    /// Positive means Partner B owes Partner A; negative means Partner A owes Partner B.
    public let netImpactToPartnerA: Decimal
    /// Optional proration breakdown for itemized receipts.
    public let taxPartnerA: Decimal
    public let taxPartnerB: Decimal
    public let tipPartnerA: Decimal
    public let tipPartnerB: Decimal

    public init(
        partnerAShare: Decimal,
        partnerBShare: Decimal,
        netImpactToPartnerA: Decimal,
        taxPartnerA: Decimal = 0,
        taxPartnerB: Decimal = 0,
        tipPartnerA: Decimal = 0,
        tipPartnerB: Decimal = 0
    ) {
        self.partnerAShare = partnerAShare
        self.partnerBShare = partnerBShare
        self.netImpactToPartnerA = netImpactToPartnerA
        self.taxPartnerA = taxPartnerA
        self.taxPartnerB = taxPartnerB
        self.tipPartnerA = tipPartnerA
        self.tipPartnerB = tipPartnerB
    }

    public func share(for role: PartnerRole) -> Decimal {
        role == .partnerA ? partnerAShare : partnerBShare
    }

    /// Amount owed by the non-paying partner on this single transaction (always >= 0).
    public var owedAmount: Decimal {
        abs(netImpactToPartnerA)
    }

    /// Who owes whom for this transaction, or nil if settled/even.
    public var debtor: PartnerRole? {
        if netImpactToPartnerA > 0 { return .partnerB }
        if netImpactToPartnerA < 0 { return .partnerA }
        return nil
    }
}

/// Live household settle-up status across all shared expenses and recorded settlements.
public struct CoupleBalanceSummary: Equatable, Sendable {
    /// Positive => Partner B owes Partner A. Negative => Partner A owes Partner B. Zero => All Settled.
    public let netOwedToPartnerA: Decimal
    public let totalSharedSpend: Decimal
    public let partnerAPaidShared: Decimal
    public let partnerBPaidShared: Decimal
    public let totalSettledVolume: Decimal
    public let unsettledTransactionCount: Int
    public let treatCountPartnerA: Int
    public let treatCountPartnerB: Int

    public var isAllSquare: Bool {
        abs(netOwedToPartnerA) < Decimal(string: "0.01")!
    }

    public var amountOwed: Decimal {
        abs(netOwedToPartnerA)
    }

    public var debtor: PartnerRole? {
        if isAllSquare { return nil }
        return netOwedToPartnerA > 0 ? .partnerB : .partnerA
    }

    public var creditor: PartnerRole? {
        if isAllSquare { return nil }
        return netOwedToPartnerA > 0 ? .partnerA : .partnerB
    }
}
