import Foundation

/// Outcome of cleaning/evaluating an incoming external transaction (Apple Pay, CSV, or Plaid).
public enum IngestionDecision: Equatable, Sendable {
    /// Transaction is Fidelity CMA core sweep noise (e.g., SPAXX auto-sweep) and should be ignored.
    case ignoredNoise(reason: String)
    /// Transaction matches an already-recorded entry (e.g. Apple Pay tap matching a posted Plaid charge).
    case mergedDuplicate(existingId: UUID)
    /// Clean transaction ready to insert (possibly auto-classified as a transfer or pre-categorized).
    case accepted(Transaction)
}

/// Normalizes external transactions from Apple Pay Shortcuts, CSV statements, and bank feeds.
/// Specifically handles Fidelity CMA core money-market sweeps (SPAXX/FDRXX) and credit card autopay
/// transfers across Chase, Amex, Bilt, Capital One, and Bank of America without double-counting.
public enum TransactionIngestionEngine {

    // MARK: - Fidelity CMA Core Sweep Noise Patterns
    private static let fidelityNoisePatterns: [String] = [
        "spaxx",
        "fdrxx",
        "fcash",
        "fidelity government money market",
        "redemption from core",
        "purchase into core",
        "reinvestment fidelity",
        "auto liquidate",
        "core account sweep",
        "cash sweep",
        "you bought fidelity",
        "you sold fidelity"
    ]

    // MARK: - Credit Card Bill Payment Patterns (Fidelity CMA <-> Credit Cards)
    private static let creditCardPaymentPatterns: [String] = [
        "chase credit crd",
        "chase card srvcs",
        "jpmorgan chase epay",
        "american express ach",
        "amex epayment",
        "amex autopay",
        "bilt rewards payment",
        "bilt protect",
        "cardless payment",
        "capital one mobile pmt",
        "capital one online pmt",
        "capital one crcardpmt",
        "bank of america bill pay",
        "bank of america credit card",
        "online payment thank you",
        "autopay payment",
        "payment thank you",
        "payment received - thank you",
        "electronic payment received"
    ]

    /// Returns true if the merchant description represents Fidelity CMA SPAXX/core sweep noise.
    public static func isFidelityCMASweepNoise(merchant: String, notes: String = "") -> Bool {
        let combined = "\(merchant) \(notes)".lowercased()
        return fidelityNoisePatterns.contains { combined.contains($0) }
    }

    /// Returns true if the merchant description is a credit card autopay/payment transfer.
    public static func isCreditCardPayment(merchant: String, notes: String = "") -> Bool {
        let combined = "\(merchant) \(notes)".lowercased()
        return creditCardPaymentPatterns.contains { combined.contains($0) }
    }

    /// Best-effort fuzzy match from a Wallet card name (e.g. "Sapphire Preferred", "Bilt", "Amex Gold")
    /// to an existing Account in the household.
    public static func matchAccount(
        cardHint: String?,
        paidBy: PartnerRole,
        accounts: [Account]
    ) -> Account? {
        guard !accounts.isEmpty else { return nil }
        let hint = (cardHint ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if !hint.isEmpty {
            // 1. Prefer accounts owned by the paying partner (or joint) whose name/institution/mask matches.
            let partnerAccounts = accounts.filter { acct in
                acct.ownership == .joint
                    || (paidBy == .partnerA && acct.ownership == .partnerA)
                    || (paidBy == .partnerB && acct.ownership == .partnerB)
            }
            if let exact = bestAccountMatch(hint: hint, in: partnerAccounts) {
                return exact
            }
            if let fallback = bestAccountMatch(hint: hint, in: accounts) {
                return fallback
            }
        }

        // Default to paying partner's first credit card, else checking, else any account.
        let owned = accounts.filter {
            (paidBy == .partnerA && $0.ownership == .partnerA)
                || (paidBy == .partnerB && $0.ownership == .partnerB)
        }
        return owned.first(where: { $0.type == .creditCard })
            ?? owned.first
            ?? accounts.first
    }

    private static func bestAccountMatch(hint: String, in candidates: [Account]) -> Account? {
        let tokens = hint.split(separator: " ").map(String.init).filter { $0.count >= 3 }
        for acct in candidates {
            let name = acct.name.lowercased()
            let inst = acct.institution.lowercased()
            let mask = (acct.mask ?? "").lowercased()
            if name.contains(hint) || hint.contains(name) || (!mask.isEmpty && hint.contains(mask)) {
                return acct
            }
            if inst.count >= 3 && (hint.contains(inst) || inst.contains(hint)) {
                return acct
            }
            if !tokens.isEmpty && tokens.allSatisfy({ name.contains($0) || inst.contains($0) }) {
                return acct
            }
        }
        return nil
    }

    /// Heuristic merchant-to-category inference for fast Apple Pay / CSV / Plaid capture.
    public static func inferCategoryId(
        merchant: String,
        kind: TransactionKind,
        categories: [FinanceCategory]
    ) -> UUID {
        if kind == .income {
            return categories.first(where: { $0.id == DefaultCategories.paycheckId })?.id
                ?? DefaultCategories.paycheckId
        }
        if kind == .transfer {
            return categories.first(where: { $0.id == DefaultCategories.transferId })?.id
                ?? DefaultCategories.transferId
        }

        let m = merchant.lowercased()
        let rules: [(keywords: [String], catId: UUID)] = [
            (["trader joe", "whole foods", "erewhon", "wegmans", "safeway", "kroger", "aldi", "costco", "h mart", "instacart", "market"], DefaultCategories.groceriesId),
            (["blue bottle", "starbucks", "maru", "blank street", "la colombe", "philz", "peet", "coffee", "matcha", "cafe", "bakery", "boba"], DefaultCategories.coffeeId),
            (["sweetgreen", "cava", "chipotle", "ramen", "sushi", "pizza", "taco", "doordash", "ubereats", "grubhub", "restaurant", "grill", "kitchen", "thai", "noodle", "burger"], DefaultCategories.diningId),
            (["uber", "lyft", "mta", "metro", "bart", "waymo", "shell", "chevron", "exxon", "parking", "transit", "lime"], DefaultCategories.transitId),
            (["spotify", "netflix", "hulu", "icloud", "apple.com/bill", "youtube", "openai", "anthropic", "nytimes", "disney", "max.com", "amazon prime"], DefaultCategories.subscriptionsId),
            (["equinox", "classpass", "soulcycle", "barry", "pilates", "gym", "cvs", "walgreens", "pharmacy", "sephora"], DefaultCategories.wellnessId),
            (["delta", "united", "american air", "jetblue", "southwest", "airbnb", "marriott", "hilton", "hyatt", "expedia", "hotel", "airline"], DefaultCategories.travelId),
            (["coned", "pge", "pg&e", "verizon", "att", "t-mobile", "comcast", "xfinity", "spectrum", "electric", "water", "utility"], DefaultCategories.utilitiesId),
            (["avalon", "rent", "bilt", "equity residential", "greystar", "bozzuto", "lease"], DefaultCategories.rentId),
            (["ikea", "cb2", "west elm", "crate & barrel", "home depot", "target", "wayfair"], DefaultCategories.homeId),
            (["uniqlo", "zara", "nike", "lululemon", "aritzia", "nordstrom", "amazon", "apple store", "j.crew"], DefaultCategories.shoppingId)
        ]

        for entry in rules {
            if entry.keywords.contains(where: { m.contains($0) }) {
                if categories.contains(where: { $0.id == entry.catId }) {
                    return entry.catId
                }
            }
        }

        return DefaultCategories.diningId
    }

    /// Evaluates an incoming transaction against Fidelity CMA noise filters, CC payment transfer detection,
    /// existing duplicate matching (e.g. Apple Pay tap + posted bank charge), and user merchant rules.
    public static func evaluateIncoming(
        date: Date,
        merchant: String,
        amount: Decimal,
        kind: TransactionKind,
        accountId: UUID,
        paidBy: PartnerRole,
        explicitCategoryId: UUID? = nil,
        explicitSplit: SplitConfiguration? = nil,
        notes: String = "",
        existingTransactions: [Transaction],
        categories: [FinanceCategory],
        rules: [TransactionRule],
        calendar: Calendar = .current
    ) -> IngestionDecision {
        let cleanMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let roundedAmount = CurrencyFormatter.roundCents(abs(amount))

        // 1. Filter Fidelity CMA SPAXX / core money-market sweep noise
        if isFidelityCMASweepNoise(merchant: cleanMerchant, notes: notes) {
            return .ignoredNoise(reason: "Fidelity CMA core sweep")
        }

        // 2. Auto-classify credit card bill payments as transfers so they never double-count
        var resolvedKind = kind
        var resolvedReviewed = false
        if isCreditCardPayment(merchant: cleanMerchant, notes: notes) {
            resolvedKind = .transfer
            resolvedReviewed = true
        } else if resolvedKind != .expense {
            resolvedReviewed = true
        }

        // 3. Deduplicate against recent transactions (same amount, same partner/account, within ±3 days)
        if let duplicate = findDuplicate(
            date: date,
            merchant: cleanMerchant,
            amount: roundedAmount,
            accountId: accountId,
            paidBy: paidBy,
            existing: existingTransactions,
            calendar: calendar
        ) {
            return .mergedDuplicate(existingId: duplicate.id)
        }

        // 4. Category + rules
        let catId: UUID
        if resolvedKind == .transfer {
            catId = DefaultCategories.transferId
        } else if let explicitCategoryId {
            catId = explicitCategoryId
        } else {
            catId = inferCategoryId(merchant: cleanMerchant, kind: resolvedKind, categories: categories)
        }

        let draft = Transaction(
            date: date,
            merchant: cleanMerchant,
            amount: roundedAmount,
            kind: resolvedKind,
            categoryId: catId,
            accountId: accountId,
            paidBy: paidBy,
            split: explicitSplit ?? .personal,
            isReviewed: resolvedReviewed,
            notes: notes
        )

        let finalTx = resolvedKind == .transfer ? draft : RulesEngine.apply(rules: rules, to: draft)
        return .accepted(finalTx)
    }

    private static func findDuplicate(
        date: Date,
        merchant: String,
        amount: Decimal,
        accountId: UUID,
        paidBy: PartnerRole,
        existing: [Transaction],
        calendar: Calendar
    ) -> Transaction? {
        let normalizedIncoming = normalizeMerchant(merchant)
        for candidate in existing {
            guard CurrencyFormatter.roundCents(candidate.amount) == amount else { continue }
            let dayDiff = abs(DateHelpers.daysBetween(candidate.date, date, calendar: calendar))
            guard dayDiff <= 3 else { continue }
            let sameOwnerOrAccount = (candidate.accountId == accountId || candidate.paidBy == paidBy)
            guard sameOwnerOrAccount else { continue }

            let normalizedCandidate = normalizeMerchant(candidate.merchant)
            if normalizedIncoming == normalizedCandidate
                || normalizedIncoming.contains(normalizedCandidate)
                || normalizedCandidate.contains(normalizedIncoming)
                || (dayDiff == 0 && candidate.accountId == accountId) {
                return candidate
            }
        }
        return nil
    }

    private static func normalizeMerchant(_ raw: String) -> String {
        raw.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .prefix(2)
            .joined(separator: " ")
    }

    /// Maps Plaid's `personal_finance_category` onto Duet categories, falling back to merchant keyword heuristics.
    public static func mapPlaidCategory(
        primary: String?,
        detailed: String?,
        merchant: String,
        kind: TransactionKind,
        categories: [FinanceCategory]
    ) -> UUID {
        if kind == .income {
            return categories.first(where: { $0.id == DefaultCategories.paycheckId })?.id ?? DefaultCategories.paycheckId
        }
        if kind == .transfer {
            return categories.first(where: { $0.id == DefaultCategories.transferId })?.id ?? DefaultCategories.transferId
        }

        let det = (detailed ?? "").uppercased()
        let pri = (primary ?? "").uppercased()

        let mapped: UUID? = {
            if det.contains("GROCER") || det.contains("SUPERMARKET") { return DefaultCategories.groceriesId }
            if det.contains("COFFEE") || det.contains("TEA") || det.contains("CAFE") { return DefaultCategories.coffeeId }
            if pri == "FOOD_AND_DRINK" { return DefaultCategories.diningId }
            if det.contains("RENT") || det.contains("MORTGAGE") { return DefaultCategories.rentId }
            if pri == "RENT_AND_UTILITIES" { return DefaultCategories.utilitiesId }
            if pri == "TRANSPORTATION" { return DefaultCategories.transitId }
            if pri == "TRAVEL" { return DefaultCategories.travelId }
            if pri == "PERSONAL_CARE" || pri == "MEDICAL" { return DefaultCategories.wellnessId }
            if det.contains("SUBSCRIPTION") || det.contains("STREAMING") { return DefaultCategories.subscriptionsId }
            if pri == "HOME_IMPROVEMENT" { return DefaultCategories.homeId }
            if pri == "GENERAL_MERCHANDISE" { return DefaultCategories.shoppingId }
            if pri == "ENTERTAINMENT" { return DefaultCategories.dateNightId }
            return nil
        }()

        if let mapped, categories.contains(where: { $0.id == mapped }) {
            return mapped
        }
        return inferCategoryId(merchant: merchant, kind: kind, categories: categories)
    }

    /// Detects P2P transfers (Venmo, Zelle, Apple Cash, Fidelity P2P) likely representing a settle-up between partners.
    public static func detectPotentialPartnerSettlement(
        transactionId: UUID,
        merchant: String,
        notes: String = "",
        amount: Decimal,
        date: Date,
        paidBy: PartnerRole,
        profile: CoupleProfile
    ) -> PotentialSettlementHint? {
        let combined = "\(merchant) \(notes)".lowercased()
        let p2pRails: [(keyword: String, method: SettlementMethod)] = [
            ("venmo", .venmo),
            ("zelle", .zelle),
            ("apple cash", .appleCash),
            ("cash app", .cash),
            ("fidelity", .bankTransfer)
        ]
        guard let matchedRail = p2pRails.first(where: { combined.contains($0.keyword) }) else {
            return nil
        }

        let otherRole = profile.otherRole(from: paidBy)
        let otherPartner = profile.partner(for: otherRole)
        let otherName = otherPartner.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let otherHandle = PaymentLinkBuilder.sanitizedVenmoHandle(otherPartner.venmoHandle)?.lowercased()

        let matchesPartner = (!otherName.isEmpty && otherName.count >= 3 && combined.contains(otherName))
            || (otherHandle != nil && combined.contains(otherHandle!))
        guard matchesPartner else { return nil }

        return PotentialSettlementHint(
            transactionId: transactionId,
            merchant: merchant,
            amount: CurrencyFormatter.roundCents(abs(amount)),
            date: date,
            fromPartner: paidBy,
            toPartner: otherRole,
            suggestedMethod: matchedRail.method
        )
    }
}

/// Hint surfaced when an ingested P2P transfer looks like a settle-up payment between the two partners.
public struct PotentialSettlementHint: Identifiable, Equatable, Sendable {
    public var id: UUID { transactionId }
    public let transactionId: UUID
    public let merchant: String
    public let amount: Decimal
    public let date: Date
    public let fromPartner: PartnerRole
    public let toPartner: PartnerRole
    public let suggestedMethod: SettlementMethod

    public init(
        transactionId: UUID,
        merchant: String,
        amount: Decimal,
        date: Date,
        fromPartner: PartnerRole,
        toPartner: PartnerRole,
        suggestedMethod: SettlementMethod
    ) {
        self.transactionId = transactionId
        self.merchant = merchant
        self.amount = amount
        self.date = date
        self.fromPartner = fromPartner
        self.toPartner = toPartner
        self.suggestedMethod = suggestedMethod
    }
}
