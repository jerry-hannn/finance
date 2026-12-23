import Foundation

/// Represents an institution offered in the Bank Sync flow (Plaid-ready abstraction).
public struct SupportedInstitution: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let iconName: String
    public let accentHex: String
    public let accountPreview: String

    public init(id: String, name: String, iconName: String, accentHex: String, accountPreview: String) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.accentHex = accentHex
        self.accountPreview = accountPreview
    }
}

/// Output returned by any BankSyncProvider (real Plaid backend or local Demo simulator).
public struct BankSyncResult: Sendable {
    public let importedAccounts: [Account]
    public let importedTransactions: [Transaction]
    public let syncedAt: Date

    public init(importedAccounts: [Account], importedTransactions: [Transaction], syncedAt: Date = Date()) {
        self.importedAccounts = importedAccounts
        self.importedTransactions = importedTransactions
        self.syncedAt = syncedAt
    }
}

/// Protocol designed for drop-in Plaid Link SDK integration once API credentials are configured.
/// Swap `DemoPlaidSyncProvider` with a live `PlaidAPISyncProvider` calling `/link/token/create`,
/// `/item/public_token/exchange`, and `/transactions/sync`.
public protocol BankSyncProvider: Sendable {
    var providerName: String { get }
    var isLivePlaidConfigured: Bool { get }
    var availableInstitutions: [SupportedInstitution] { get }
    func simulateConnection(
        institutionId: String,
        ownership: AccountOwnership,
        paidBy: PartnerRole,
        referenceDate: Date
    ) async throws -> BankSyncResult
}

public enum BankSyncError: Error, LocalizedError, Sendable {
    case institutionNotFound
    case credentialsMissing

    public var errorDescription: String? {
        switch self {
        case .institutionNotFound:
            return "Selected institution could not be found."
        case .credentialsMissing:
            return "Plaid API credentials are not configured yet. Use Manual Entry, CSV Import, or Demo Sync."
        }
    }
}

/// Local Plaid-compatible sandbox provider that lets couples experience bank sync immediately without API keys.
public struct DemoPlaidSyncProvider: BankSyncProvider {
    public let providerName = "Plaid Sandbox (Offline Demo)"
    public let isLivePlaidConfigured = false

    public init() {}

    public let availableInstitutions: [SupportedInstitution] = [
        SupportedInstitution(id: "chase", name: "Chase", iconName: "building.columns", accentHex: "#60A5FA", accountPreview: "Total Checking & Sapphire"),
        SupportedInstitution(id: "amex", name: "American Express", iconName: "creditcard", accentHex: "#FBBF24", accountPreview: "Amex Gold Card"),
        SupportedInstitution(id: "sofi", name: "SoFi", iconName: "banknote", accentHex: "#34D399", accountPreview: "High-Yield Savings (4.3% APY)"),
        SupportedInstitution(id: "fidelity", name: "Fidelity", iconName: "chart.line.uptrend.xyaxis", accentHex: "#4ADE80", accountPreview: "Individual Brokerage"),
        SupportedInstitution(id: "bilt", name: "Bilt Rewards", iconName: "house", accentHex: "#D4D4D8", accountPreview: "Bilt Mastercard")
    ]

    public func simulateConnection(
        institutionId: String,
        ownership: AccountOwnership,
        paidBy: PartnerRole,
        referenceDate: Date = Date()
    ) async throws -> BankSyncResult {
        guard let inst = availableInstitutions.first(where: { $0.id == institutionId }) else {
            throw BankSyncError.institutionNotFound
        }

        let calendar = Calendar.current
        let acctId = UUID()
        let account: Account
        var txs: [Transaction] = []

        switch inst.id {
        case "amex":
            account = Account(
                id: acctId,
                name: "Amex Gold (Synced)",
                institution: "American Express",
                type: .creditCard,
                ownership: ownership,
                balance: 412.65,
                creditLimit: 12000,
                apr: 21.99,
                mask: "3008",
                isManual: false,
                externalProviderId: "demo_plaid_amex",
                lastSyncedAt: referenceDate
            )
            txs = [
                Transaction(
                    date: calendar.date(byAdding: .day, value: -1, to: referenceDate) ?? referenceDate,
                    merchant: "Trader Joe's",
                    amount: 86.40,
                    kind: .expense,
                    categoryId: DefaultCategories.groceriesId,
                    accountId: acctId,
                    paidBy: paidBy,
                    split: .even,
                    isReviewed: false
                ),
                Transaction(
                    date: calendar.date(byAdding: .day, value: -3, to: referenceDate) ?? referenceDate,
                    merchant: "Sweetgreen",
                    amount: 34.80,
                    kind: .expense,
                    categoryId: DefaultCategories.diningId,
                    accountId: acctId,
                    paidBy: paidBy,
                    split: .even,
                    isReviewed: false
                )
            ]
        case "sofi":
            account = Account(
                id: acctId,
                name: "SoFi Vault HYSA",
                institution: "SoFi",
                type: .savings,
                ownership: ownership,
                balance: 8450.00,
                apr: 4.30,
                mask: "9102",
                isManual: false,
                externalProviderId: "demo_plaid_sofi",
                lastSyncedAt: referenceDate
            )
        case "fidelity":
            account = Account(
                id: acctId,
                name: "Fidelity Go Brokerage",
                institution: "Fidelity",
                type: .investment,
                ownership: ownership,
                balance: 14200.00,
                mask: "7741",
                isManual: false,
                externalProviderId: "demo_plaid_fidelity",
                lastSyncedAt: referenceDate
            )
        case "bilt":
            account = Account(
                id: acctId,
                name: "Bilt Mastercard",
                institution: "Bilt Rewards",
                type: .creditCard,
                ownership: ownership,
                balance: 2650.00,
                creditLimit: 8000,
                apr: 24.49,
                mask: "5510",
                isManual: false,
                externalProviderId: "demo_plaid_bilt",
                lastSyncedAt: referenceDate
            )
        default:
            account = Account(
                id: acctId,
                name: "\(inst.name) Checking",
                institution: inst.name,
                type: .checking,
                ownership: ownership,
                balance: 3240.50,
                mask: "4421",
                isManual: false,
                externalProviderId: "demo_plaid_\(inst.id)",
                lastSyncedAt: referenceDate
            )
            txs = [
                Transaction(
                    date: calendar.date(byAdding: .day, value: -2, to: referenceDate) ?? referenceDate,
                    merchant: "Blue Bottle Coffee",
                    amount: 14.50,
                    kind: .expense,
                    categoryId: DefaultCategories.coffeeId,
                    accountId: acctId,
                    paidBy: paidBy,
                    split: .even,
                    isReviewed: false
                )
            ]
        }

        return BankSyncResult(importedAccounts: [account], importedTransactions: txs, syncedAt: referenceDate)
    }
}
