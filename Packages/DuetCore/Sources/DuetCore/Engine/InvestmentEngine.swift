import Foundation

public struct AssetAllocationSlice: Identifiable, Equatable, Sendable {
    public var id: AssetClass { assetClass }
    public let assetClass: AssetClass
    public let value: Decimal
    public let sharePercent: Double

    public init(assetClass: AssetClass, value: Decimal, sharePercent: Double) {
        self.assetClass = assetClass
        self.value = value
        self.sharePercent = sharePercent
    }
}

public struct PortfolioSummary: Equatable, Sendable {
    public let totalValue: Decimal
    public let totalCostBasis: Decimal
    public let unrealizedGain: Decimal
    public let unrealizedReturnPercent: Double
    public let allocations: [AssetAllocationSlice]
    public let holdings: [InvestmentHolding]
}

/// Evaluates investment holdings, unrealized return, and asset-class allocation filtered by HouseholdLens.
public enum InvestmentEngine {

    public static func portfolioSummary(
        holdings: [InvestmentHolding],
        accounts: [Account],
        lens: HouseholdLens
    ) -> PortfolioSummary {
        let accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })

        var weightedHoldings: [(InvestmentHolding, Decimal)] = []
        var totalValue: Decimal = 0
        var trackedValueForReturn: Decimal = 0
        var totalCost: Decimal = 0
        var classTotals: [AssetClass: Decimal] = [:]

        for holding in holdings {
            guard let account = accountMap[holding.accountId], !account.isHidden else { continue }
            let weight: Decimal
            switch lens {
            case .ours: weight = 1
            case .partnerA:
                weight = account.ownership == .partnerA ? 1 : (account.ownership == .joint ? Decimal(string: "0.5")! : 0)
            case .partnerB:
                weight = account.ownership == .partnerB ? 1 : (account.ownership == .joint ? Decimal(string: "0.5")! : 0)
            }
            guard weight > 0 else { continue }

            let val = CurrencyFormatter.roundCents(holding.marketValue * weight)
            totalValue += val
            if holding.hasCostBasis {
                let cost = CurrencyFormatter.roundCents(holding.totalCost * weight)
                trackedValueForReturn += val
                totalCost += cost
            }
            classTotals[holding.assetClass, default: 0] += val
            weightedHoldings.append((holding, val))
        }

        let gain = CurrencyFormatter.roundCents(trackedValueForReturn - totalCost)
        let returnPct: Double
        if totalCost > 0 {
            returnPct = (NSDecimalNumber(decimal: gain).doubleValue / NSDecimalNumber(decimal: totalCost).doubleValue) * 100.0
        } else {
            returnPct = 0
        }

        let totalDouble = NSDecimalNumber(decimal: totalValue).doubleValue
        let allocations = classTotals.map { (assetClass, value) -> AssetAllocationSlice in
            let pct = totalDouble > 0 ? (NSDecimalNumber(decimal: value).doubleValue / totalDouble) * 100.0 : 0
            return AssetAllocationSlice(assetClass: assetClass, value: CurrencyFormatter.roundCents(value), sharePercent: pct)
        }.sorted { $0.value > $1.value }

        let sortedHoldings = weightedHoldings.sorted { $0.1 > $1.1 }.map(\.0)

        return PortfolioSummary(
            totalValue: CurrencyFormatter.roundCents(totalValue),
            totalCostBasis: CurrencyFormatter.roundCents(totalCost),
            unrealizedGain: gain,
            unrealizedReturnPercent: returnPct,
            allocations: allocations,
            holdings: sortedHoldings
        )
    }
}
