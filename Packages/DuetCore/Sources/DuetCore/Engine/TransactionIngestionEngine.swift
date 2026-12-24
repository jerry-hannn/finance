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
        "chase epay",
        "chase card payment",
        "chase card pmt",
        "chase credit card",
        "direct debit chase",
        "american express ach",
        "american express epayment",
        "direct debit american express",
        "direct debit amex",
        "amex epayment",
        "amex autopay",
        "amex payment",
        "amex pmt",
        "direct debit bilt card pmt",
        "bilt card pmt",
        "bilt card",
        "bilt mastercard",
        "bilt rewards",
        "bilt payment",
        "bilt autopay",
        "bilt epay",
        "bilt pmt",
        "bilt technologies",
        "bps*bilt",
        "cardless",
        "wells fargo card",
        "wellsfargo card",
        "wf credit card",
        "wells fargo bilt",
        "capital one mobile pmt",
        "capital one online pmt",
        "capital one crcardpmt",
        "capital one card",
        "capital one autopay",
        "capital one payment",
        "capital one pmt",
        "cap one pmt",
        "direct debit capital one",
        "bank of america bill pay",
        "bank of america credit card",
        "bank of america card",
        "bank of america epay",
        "bank of america autopay",
        "bank of america pmt",
        "direct debit bank of america",
        "boa credit card",
        "bofa credit card",
        "citi autopay",
        "citi card online",
        "discover e-payment",
        "apple card gsbank payment",
        "gsbank payment",
        "credit card payment",
        "credit crd epay",
        "crcardpmt",
        "card pmt",
        "online payment thank you",
        "automatic payment - thank you",
        "mobile payment - thank you",
        "autopay payment",
        "payment thank you",
        "payment received - thank you",
        "electronic payment received"
    ]

    // MARK: - Brokerage & Investment Transfer Patterns (excluded from monthly spending)
    private static let investmentTransferPatterns: [String] = [
        "robinhood",
        "vanguard",
        "charles schwab",
        "schwab brokerage",
        "schwab one",
        "wealthfront",
        "betterment",
        "coinbase",
        "e*trade",
        "etrade",
        "webull",
        "interactive brokers",
        "ibkr",
        "m1 finance",
        "acorns",
        "sofi invest",
        "sofi securities",
        "public.com",
        "public holdings",
        "treasurydirect",
        "treasury direct",
        "fidelity brokerage",
        "fidelity ira",
        "fidelity roth",
        "fidelity 401",
        "fidelity invest",
        "roth ira",
        "ira contribution",
        "401k contribution",
        "kraken",
        "gemini trust",
        "empower retirement",
        "tiaa",
        "t. rowe price"
    ]

    // MARK: - Internal / Savings Bank Transfer Patterns
    private static let bankTransferPatterns: [String] = [
        "internal transfer",
        "online transfer",
        "account transfer",
        "transfer to savings",
        "transfer from savings",
        "transfer to checking",
        "transfer from checking",
        "hysa transfer"
    ]

    private static func containsWholeWord(_ word: String, in text: String) -> Bool {
        let tokens = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        return tokens.contains(word.lowercased())
    }

    /// Combines merchant and bank description notes while ignoring Apple Pay wallet card labels
    /// (e.g. "Apple Pay (Bilt Mastercard)") so card-name notes never trigger bill-payment rules.
    private static func descriptionForClassification(merchant: String, notes: String) -> String {
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedNotes.lowercased().hasPrefix("apple pay") {
            return merchant.lowercased()
        }
        return "\(merchant) \(trimmedNotes)".lowercased()
    }

    /// Returns true if the merchant description represents Fidelity CMA SPAXX/core sweep noise.
    public static func isFidelityCMASweepNoise(merchant: String, notes: String = "") -> Bool {
        let combined = descriptionForClassification(merchant: merchant, notes: notes)
        return fidelityNoisePatterns.contains { combined.contains($0) }
    }

    /// Returns true if the transaction represents a credit card bill payment (either CMA outflow
    /// or the matching payment credit on the card account), never an apartment rent charge or card purchase.
    public static func isCreditCardPayment(
        merchant: String,
        notes: String = "",
        plaidPrimary: String? = nil,
        plaidDetailed: String? = nil,
        accountType: AccountType? = nil,
        rawKind: TransactionKind? = nil
    ) -> Bool {
        let det = (plaidDetailed ?? "").uppercased()
        let pri = (plaidPrimary ?? "").uppercased()
        if det == "LOAN_PAYMENTS_CREDIT_CARD_PAYMENT" || det.contains("CREDIT_CARD_PAYMENT") {
            return true
        }

        // Purchases charged ON a credit card are expenses, never credit card bill payments.
        if accountType == .creditCard && rawKind == .expense {
            return false
        }

        let combined = descriptionForClassification(merchant: merchant, notes: notes)

        // Explicit Bilt rent / BiltProtect debit charges are real housing rent, not card bill payments.
        if combined.contains("bilt rent") || combined.contains("biltprotect") || combined.contains("bilt protect") {
            return false
        }

        if creditCardPaymentPatterns.contains(where: { combined.contains($0) }) {
            return true
        }

        // Bare "Bilt" ACH debits (e.g. "Bilt", "DIRECT DEBIT BILT") without "rent" are Bilt card bill payments.
        if containsWholeWord("bilt", in: combined) && !combined.contains("rent") {
            return true
        }

        // On a credit card account, incoming credits labeled payment/autopay/Fidelity/ACH are card payments, not income.
        if accountType == .creditCard && rawKind == .income {
            let cardCreditHints = [
                "payment", "autopay", "pmt", "epay", "thank you",
                "fidelity", "ach", "bill pay", "directpay"
            ]
            if pri == "LOAN_PAYMENTS" || pri == "TRANSFER_IN" || cardCreditHints.contains(where: { combined.contains($0) }) {
                return true
            }
        }

        return false
    }

    /// Returns true if the transaction represents a transfer to/from an investment or brokerage account
    /// (e.g. Robinhood, Vanguard, Schwab, IRA) that should be categorized under Investments and excluded from monthly spending.
    public static func isInvestmentTransfer(
        merchant: String,
        notes: String = "",
        plaidPrimary: String? = nil,
        plaidDetailed: String? = nil,
        accountType: AccountType? = nil
    ) -> Bool {
        let det = (plaidDetailed ?? "").uppercased()
        if det.contains("INVESTMENT_AND_RETIREMENT") || det.contains("INVESTMENT") || det.contains("BROKERAGE") {
            return true
        }
        if accountType == .creditCard {
            return false
        }
        let combined = descriptionForClassification(merchant: merchant, notes: notes)
        return investmentTransferPatterns.contains { combined.contains($0) }
    }

    /// Returns true if the transaction represents a bank-to-bank or savings account transfer (never Venmo/Zelle P2P spend).
    public static func isBankTransfer(
        merchant: String,
        notes: String = "",
        plaidPrimary: String? = nil,
        plaidDetailed: String? = nil
    ) -> Bool {
        let det = (plaidDetailed ?? "").uppercased()
        if det == "TRANSFER_OUT_ACCOUNT_TRANSFER"
            || det == "TRANSFER_IN_ACCOUNT_TRANSFER"
            || det == "TRANSFER_OUT_SAVINGS"
            || det == "TRANSFER_IN_SAVINGS" {
            return true
        }
        let combined = descriptionForClassification(merchant: merchant, notes: notes)
        return bankTransferPatterns.contains { combined.contains($0) }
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
            if isCreditCardPayment(merchant: merchant) {
                return categories.first(where: { $0.id == DefaultCategories.creditCardPaymentId })?.id
                    ?? DefaultCategories.transferId
            }
            if isInvestmentTransfer(merchant: merchant) {
                return categories.first(where: { $0.id == DefaultCategories.investmentsId })?.id
                    ?? DefaultCategories.transferId
            }
            return categories.first(where: { $0.id == DefaultCategories.transferId })?.id
                ?? DefaultCategories.transferId
        }

        let m = merchant.lowercased()

        if isInvestmentTransfer(merchant: m) {
            return categories.first(where: { $0.id == DefaultCategories.investmentsId })?.id
                ?? DefaultCategories.investmentsId
        }
        if isCreditCardPayment(merchant: m) {
            return categories.first(where: { $0.id == DefaultCategories.creditCardPaymentId })?.id
                ?? DefaultCategories.creditCardPaymentId
        }

        let rules: [(keywords: [String], catId: UUID)] = [
            (["trader joe", "whole foods", "erewhon", "wegmans", "safeway", "kroger", "aldi", "costco", "h mart", "instacart", "grocery", "supermarket", "sprouts"], DefaultCategories.groceriesId),
            (["blue bottle", "starbucks", "maru", "blank street", "la colombe", "philz", "peet", "coffee", "matcha", "cafe", "bakery", "boba"], DefaultCategories.coffeeId),
            (["sweetgreen", "cava", "chipotle", "ramen", "sushi", "pizza", "taco", "doordash", "ubereats", "grubhub", "restaurant", "grill", "kitchen", "thai", "noodle", "burger"], DefaultCategories.diningId),
            (["uber", "lyft", "mta", "metro", "bart", "waymo", "shell", "chevron", "exxon", "parking", "transit", "lime"], DefaultCategories.transitId),
            (["spotify", "netflix", "hulu", "icloud", "apple.com/bill", "youtube", "openai", "anthropic", "nytimes", "disney", "max.com", "amazon prime"], DefaultCategories.subscriptionsId),
            (["amc", "regal", "alamo drafthouse", "cinemark", "movie", "cinema", "theater", "theatre", "ticketmaster", "stubhub", "seatgeek", "live nation", "axs", "eventbrite", "bowling", "arcade", "museum", "zoo", "aquarium", "concert", "comedy", "steam", "playstation", "nintendo", "xbox", "riot games", "mini golf", "topgolf"], DefaultCategories.entertainmentId),
            (["equinox", "classpass", "soulcycle", "barry", "pilates", "gym", "cvs", "walgreens", "pharmacy", "sephora"], DefaultCategories.wellnessId),
            (["delta", "united", "american air", "jetblue", "southwest", "airbnb", "marriott", "hilton", "hyatt", "expedia", "hotel", "airline"], DefaultCategories.travelId),
            (["coned", "pge", "pg&e", "verizon", "att", "t-mobile", "comcast", "xfinity", "spectrum", "electric", "water", "utility"], DefaultCategories.utilitiesId),
            (["avalon", "bilt rent", "biltprotect", "bilt protect", "rentcafe", "equity residential", "greystar", "bozzuto", "appfolio", "realpage", "yardi", "rent", "lease", "mortgage"], DefaultCategories.rentId),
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

        return categories.first(where: { $0.id == DefaultCategories.otherId })?.id
            ?? DefaultCategories.otherId
    }

    /// Evaluates an incoming transaction against Fidelity CMA noise filters, CC payment & investment transfer detection,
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
        plaidPrimary: String? = nil,
        plaidDetailed: String? = nil,
        accountType: AccountType? = nil,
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

        // 2. Auto-classify credit card payments, investment contributions, and internal bank transfers
        //    as `.transfer` so they never double-count as monthly spending or income.
        var resolvedKind = kind
        var resolvedReviewed = false
        var forcedTransferCategoryId: UUID? = nil

        if isCreditCardPayment(
            merchant: cleanMerchant,
            notes: notes,
            plaidPrimary: plaidPrimary,
            plaidDetailed: plaidDetailed,
            accountType: accountType,
            rawKind: kind
        ) {
            resolvedKind = .transfer
            resolvedReviewed = true
            forcedTransferCategoryId = categories.first(where: { $0.id == DefaultCategories.creditCardPaymentId })?.id
                ?? DefaultCategories.creditCardPaymentId
        } else if isInvestmentTransfer(
            merchant: cleanMerchant,
            notes: notes,
            plaidPrimary: plaidPrimary,
            plaidDetailed: plaidDetailed,
            accountType: accountType
        ) {
            resolvedKind = .transfer
            resolvedReviewed = true
            forcedTransferCategoryId = categories.first(where: { $0.id == DefaultCategories.investmentsId })?.id
                ?? DefaultCategories.investmentsId
        } else if isBankTransfer(
            merchant: cleanMerchant,
            notes: notes,
            plaidPrimary: plaidPrimary,
            plaidDetailed: plaidDetailed
        ) {
            resolvedKind = .transfer
            resolvedReviewed = true
            forcedTransferCategoryId = categories.first(where: { $0.id == DefaultCategories.transferId })?.id
                ?? DefaultCategories.transferId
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
        if let forced = forcedTransferCategoryId {
            catId = forced
        } else if resolvedKind == .transfer {
            catId = explicitCategoryId ?? (categories.first(where: { $0.id == DefaultCategories.transferId })?.id ?? DefaultCategories.transferId)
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

    private static let genericMerchantTokens: Set<String> = [
        "dnh", "tst", "sq", "sp", "pp", "paypal", "apl", "apple", "amz", "pos",
        "ach", "com", "net", "org", "inc", "llc", "corp", "card", "payment",
        "online", "store", "shop", "purchase", "debit", "credit", "bill", "pay",
        "www", "http", "https", "usa", "the", "and"
    ]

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
        let incomingBrandTokens = distinctiveMerchantTokens(merchant)
        for candidate in existing {
            guard CurrencyFormatter.roundCents(candidate.amount) == amount else { continue }
            let dayDiff = abs(DateHelpers.daysBetween(candidate.date, date, calendar: calendar))
            let maxDays = candidate.isPending ? 7 : 3
            guard dayDiff <= maxDays else { continue }
            let sameOwnerOrAccount = (candidate.accountId == accountId || candidate.paidBy == paidBy)
            guard sameOwnerOrAccount else { continue }

            let normalizedCandidate = normalizeMerchant(candidate.merchant)
            let candidateBrandTokens = distinctiveMerchantTokens(candidate.merchant)
            let sharesBrandToken = !incomingBrandTokens.isEmpty && !incomingBrandTokens.isDisjoint(with: candidateBrandTokens)

            if normalizedIncoming == normalizedCandidate
                || (!normalizedIncoming.isEmpty && !normalizedCandidate.isEmpty && (normalizedIncoming.contains(normalizedCandidate) || normalizedCandidate.contains(normalizedIncoming)))
                || sharesBrandToken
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

    private static func distinctiveMerchantTokens(_ raw: String) -> Set<String> {
        let tokens = raw.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { token in
                token.count >= 4
                    && !genericMerchantTokens.contains(token)
                    && token.contains(where: \.isLetter)
            }
        return Set(tokens)
    }

    /// Maps Plaid's `personal_finance_category` onto Duet categories, falling back to merchant keyword heuristics
    /// and finally `Other` (never mislabeling unknown bank activity as Dining Out).
    public static func mapPlaidCategory(
        primary: String?,
        detailed: String?,
        merchant: String,
        kind: TransactionKind,
        categories: [FinanceCategory],
        notes: String = "",
        accountType: AccountType? = nil
    ) -> UUID {
        if isCreditCardPayment(
            merchant: merchant,
            notes: notes,
            plaidPrimary: primary,
            plaidDetailed: detailed,
            accountType: accountType,
            rawKind: kind
        ) {
            return categories.first(where: { $0.id == DefaultCategories.creditCardPaymentId })?.id
                ?? DefaultCategories.creditCardPaymentId
        }
        if isInvestmentTransfer(
            merchant: merchant,
            notes: notes,
            plaidPrimary: primary,
            plaidDetailed: detailed,
            accountType: accountType
        ) {
            return categories.first(where: { $0.id == DefaultCategories.investmentsId })?.id
                ?? DefaultCategories.investmentsId
        }
        if kind == .income {
            let det = (detailed ?? "").uppercased()
            if det.contains("INTEREST") || det.contains("DIVIDEND") || det.contains("OTHER") {
                return categories.first(where: { $0.id == DefaultCategories.sideHustleId })?.id ?? DefaultCategories.paycheckId
            }
            return categories.first(where: { $0.id == DefaultCategories.paycheckId })?.id ?? DefaultCategories.paycheckId
        }
        if kind == .transfer || isBankTransfer(merchant: merchant, notes: notes, plaidPrimary: primary, plaidDetailed: detailed) {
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
            if pri == "ENTERTAINMENT" { return DefaultCategories.entertainmentId }
            if pri == "BANK_FEES" || pri == "GOVERNMENT_AND_NON_PROFIT" || pri == "LOAN_PAYMENTS" {
                return DefaultCategories.otherId
            }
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
