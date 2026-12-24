import Foundation

/// Duet's core expense-splitting engine supporting 8 split modes, itemized receipt tax/tip proration,
/// penny-accurate rounding, budget-true economic cost allocation, and live settle-up balances.
public enum SplitEngine {

    /// Resolves the SplitMode when assigning 100% of an expense to `ownerRole` (handling Authorized User cards):
    /// - If `ownerRole == paidBy`, it's the cardholder's own solo expense (`.personal`, $0 debt).
    /// - If `ownerRole != paidBy`, the other partner used an AU card / was paid for (`.paidForPartner`, 100% owed back to `paidBy`).
    public static func soloSplitMode(forOwner ownerRole: PartnerRole, paidBy: PartnerRole) -> SplitMode {
        ownerRole == paidBy ? .personal : .paidForPartner
    }

    /// Computes exact partner shares and settle-up debt impact for a single transaction.
    public static func computeSplit(
        for transaction: Transaction,
        profile: CoupleProfile
    ) -> ComputedSplit {
        let total = CurrencyFormatter.roundCents(abs(transaction.amount))
        guard transaction.kind == .expense, total > 0 else {
            return ComputedSplit(partnerAShare: 0, partnerBShare: 0, netImpactToPartnerA: 0)
        }

        var shareA: Decimal = 0
        var shareB: Decimal = 0
        var taxA: Decimal = 0
        var taxB: Decimal = 0
        var tipA: Decimal = 0
        var tipB: Decimal = 0

        switch transaction.split.mode {
        case .personal, .treat:
            if transaction.paidBy == .partnerA {
                shareA = total
                shareB = 0
            } else {
                shareA = 0
                shareB = total
            }
            return ComputedSplit(
                partnerAShare: shareA,
                partnerBShare: shareB,
                netImpactToPartnerA: 0
            )

        case .paidForPartner:
            if transaction.paidBy == .partnerA {
                shareA = 0
                shareB = total
            } else {
                shareA = total
                shareB = 0
            }

        case .even:
            shareA = CurrencyFormatter.roundCents(total / 2)
            shareB = CurrencyFormatter.roundCents(total - shareA)

        case .incomeProportional:
            let ratioA = Decimal(profile.partnerAIncomeRatio)
            shareA = CurrencyFormatter.roundCents(total * ratioA)
            shareB = CurrencyFormatter.roundCents(total - shareA)

        case .customPercentage:
            let clamped = min(max(transaction.split.partnerAPercentage, 0), 100)
            let ratioA = Decimal(clamped / 100.0)
            shareA = CurrencyFormatter.roundCents(total * ratioA)
            shareB = CurrencyFormatter.roundCents(total - shareA)

        case .exactAmounts:
            let reqA = CurrencyFormatter.roundCents(max(0, transaction.split.partnerAExactAmount))
            let reqB = CurrencyFormatter.roundCents(max(0, transaction.split.partnerBExactAmount))
            let reqSum = reqA + reqB
            if reqSum == 0 {
                shareA = CurrencyFormatter.roundCents(total / 2)
                shareB = CurrencyFormatter.roundCents(total - shareA)
            } else if reqSum == total {
                shareA = reqA
                shareB = reqB
            } else {
                // Gracefully normalize proportionally if exact inputs don't sum to edited amount.
                let ratioA = NSDecimalNumber(decimal: reqA).doubleValue / NSDecimalNumber(decimal: reqSum).doubleValue
                shareA = CurrencyFormatter.roundCents(total * Decimal(ratioA))
                shareB = CurrencyFormatter.roundCents(total - shareA)
            }

        case .itemizedReceipt:
            let items = transaction.split.lineItems
            if items.isEmpty {
                shareA = CurrencyFormatter.roundCents(total / 2)
                shareB = CurrencyFormatter.roundCents(total - shareA)
            } else {
                var subA: Decimal = 0
                var subB: Decimal = 0
                let fairRatioA = Decimal(profile.partnerAIncomeRatio)

                for item in items {
                    let amt = CurrencyFormatter.roundCents(max(0, item.amount))
                    switch item.assignment {
                    case .partnerA:
                        subA += amt
                    case .partnerB:
                        subB += amt
                    case .sharedEven:
                        let half = CurrencyFormatter.roundCents(amt / 2)
                        subA += half
                        subB += (amt - half)
                    case .sharedFair:
                        let fairA = CurrencyFormatter.roundCents(amt * fairRatioA)
                        subA += fairA
                        subB += (amt - fairA)
                    }
                }

                let subtotal = subA + subB
                let ratioA: Double
                if subtotal > 0 {
                    ratioA = NSDecimalNumber(decimal: subA).doubleValue / NSDecimalNumber(decimal: subtotal).doubleValue
                } else {
                    ratioA = 0.5
                }

                let tax = CurrencyFormatter.roundCents(max(0, transaction.split.receiptTax))
                let tip = CurrencyFormatter.roundCents(max(0, transaction.split.receiptTip))

                taxA = CurrencyFormatter.roundCents(tax * Decimal(ratioA))
                taxB = CurrencyFormatter.roundCents(tax - taxA)
                tipA = CurrencyFormatter.roundCents(tip * Decimal(ratioA))
                tipB = CurrencyFormatter.roundCents(tip - tipA)

                let rawA = subA + taxA + tipA
                let rawB = subB + taxB + tipB
                let rawTotal = rawA + rawB

                if rawTotal == total {
                    shareA = rawA
                    shareB = rawB
                } else if rawTotal > 0 {
                    let fullRatioA = NSDecimalNumber(decimal: rawA).doubleValue / NSDecimalNumber(decimal: rawTotal).doubleValue
                    shareA = CurrencyFormatter.roundCents(total * Decimal(fullRatioA))
                    shareB = CurrencyFormatter.roundCents(total - shareA)
                } else {
                    shareA = CurrencyFormatter.roundCents(total / 2)
                    shareB = CurrencyFormatter.roundCents(total - shareA)
                }
            }
        }

        // Compute running-tab impact (zero if already marked settled on the transaction).
        let netImpact: Decimal
        if transaction.split.isSettled {
            netImpact = 0
        } else {
            switch transaction.paidBy {
            case .partnerA:
                // Partner A paid the full amount; Partner B owes Partner A their share.
                netImpact = shareB
            case .partnerB:
                // Partner B paid the full amount; Partner A owes Partner B their share.
                netImpact = -shareA
            }
        }

        return ComputedSplit(
            partnerAShare: shareA,
            partnerBShare: shareB,
            netImpactToPartnerA: netImpact,
            taxPartnerA: taxA,
            taxPartnerB: taxB,
            tipPartnerA: tipA,
            tipPartnerB: tipB
        )
    }

    /// Computes the true economic amount of a transaction under a specific HouseholdLens.
    /// Prevents double counting when splitting expenses!
    public static func effectiveAmount(
        for transaction: Transaction,
        lens: HouseholdLens,
        profile: CoupleProfile
    ) -> Decimal {
        switch transaction.kind {
        case .expense:
            switch lens {
            case .ours:
                return CurrencyFormatter.roundCents(transaction.amount)
            case .partnerA:
                return computeSplit(for: transaction, profile: profile).partnerAShare
            case .partnerB:
                return computeSplit(for: transaction, profile: profile).partnerBShare
            }
        case .income:
            switch lens {
            case .ours:
                return CurrencyFormatter.roundCents(transaction.amount)
            case .partnerA:
                return transaction.paidBy == .partnerA ? CurrencyFormatter.roundCents(transaction.amount) : 0
            case .partnerB:
                return transaction.paidBy == .partnerB ? CurrencyFormatter.roundCents(transaction.amount) : 0
            }
        case .transfer:
            return 0
        }
    }

    /// Computes total receipt sum from line items + tax + tip.
    public static func receiptTotal(
        lineItems: [ReceiptLineItem],
        tax: Decimal,
        tip: Decimal
    ) -> Decimal {
        let sub = lineItems.reduce(Decimal(0)) { $0 + max(0, $1.amount) }
        return CurrencyFormatter.roundCents(sub + max(0, tax) + max(0, tip))
    }

    /// Computes the live CoupleBalanceSummary across all expenses and recorded settlements.
    public static func computeBalanceSummary(
        transactions: [Transaction],
        settlements: [Settlement],
        profile: CoupleProfile
    ) -> CoupleBalanceSummary {
        var netOwedToPartnerA: Decimal = 0
        var totalSharedSpend: Decimal = 0
        var partnerAPaidShared: Decimal = 0
        var partnerBPaidShared: Decimal = 0
        var unsettledCount = 0
        var treatsA = 0
        var treatsB = 0

        for tx in transactions where tx.kind == .expense {
            guard !profile.isBeforeTrackingStart(tx.date) else { continue }
            if tx.split.mode == .treat {
                totalSharedSpend += tx.amount
                if tx.paidBy == .partnerA {
                    partnerAPaidShared += tx.amount
                    treatsA += 1
                } else {
                    partnerBPaidShared += tx.amount
                    treatsB += 1
                }
                continue
            }

            guard tx.split.mode != .personal else { continue }

            totalSharedSpend += tx.amount
            if tx.paidBy == .partnerA {
                partnerAPaidShared += tx.amount
            } else {
                partnerBPaidShared += tx.amount
            }

            let computed = computeSplit(for: tx, profile: profile)
            if computed.netImpactToPartnerA != 0 {
                unsettledCount += 1
                netOwedToPartnerA += computed.netImpactToPartnerA
            }
        }

        var totalSettled: Decimal = 0
        for settlement in settlements {
            guard !profile.isBeforeTrackingStart(settlement.date) else { continue }
            let amt = CurrencyFormatter.roundCents(settlement.amount)
            totalSettled += amt
            if settlement.fromPartner == .partnerB && settlement.toPartner == .partnerA {
                // Partner B paid Partner A -> lowers what B owes A.
                netOwedToPartnerA -= amt
            } else if settlement.fromPartner == .partnerA && settlement.toPartner == .partnerB {
                // Partner A paid Partner B -> lowers what A owes B (shifts net toward A).
                netOwedToPartnerA += amt
            }
        }

        return CoupleBalanceSummary(
            netOwedToPartnerA: CurrencyFormatter.roundCents(netOwedToPartnerA),
            totalSharedSpend: CurrencyFormatter.roundCents(totalSharedSpend),
            partnerAPaidShared: CurrencyFormatter.roundCents(partnerAPaidShared),
            partnerBPaidShared: CurrencyFormatter.roundCents(partnerBPaidShared),
            totalSettledVolume: CurrencyFormatter.roundCents(totalSettled),
            unsettledTransactionCount: unsettledCount,
            treatCountPartnerA: treatsA,
            treatCountPartnerB: treatsB
        )
    }

    /// Generates a friendly copyable message for Venmo / Apple Cash / iMessage settle-up.
    public static func settleUpMessage(
        summary: CoupleBalanceSummary,
        profile: CoupleProfile
    ) -> String {
        guard let debtor = summary.debtor, let creditor = summary.creditor else {
            return "We're all settled on Duet."
        }
        let debtorName = profile.partner(for: debtor).name
        let creditorName = profile.partner(for: creditor).name
        let amount = CurrencyFormatter.format(summary.amountOwed, currencyCode: profile.currencyCode)
        return "Hey \(creditorName) — settling up our Duet tab (\(amount)) from \(debtorName)."
    }
}
