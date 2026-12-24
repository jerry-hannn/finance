import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Cloudflare Worker DTOs

public struct CloudflareHealthResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let service: String
    public let plaidEnv: String
    public let plaidConfigured: Bool
    public let maxTrialSlots: Int
}

public struct HouseholdPairingResponse: Codable, Equatable, Sendable {
    public let householdId: String
    public let syncToken: String
    public let inviteCode: String
}

public struct RemoteWorkspaceEnvelope: Codable, Equatable, Sendable {
    public let householdId: String
    public let inviteCode: String?
    public let version: Int
    public let updatedAt: String
    public let workspace: DuetWorkspaceData?
}

public enum WorkspacePushResult: Equatable, Sendable {
    case saved(version: Int, updatedAt: String)
    case conflict(version: Int, remoteWorkspace: DuetWorkspaceData?)
}

public struct PlaidLinkedItemSummary: Codable, Equatable, Identifiable, Sendable {
    public var id: String { itemId }
    public let itemId: String
    public let partnerRole: PartnerRole
    public let institutionId: String
    public let institutionName: String
    public let status: String
    public let errorMessage: String?
    public let lastSyncedAt: String?

    public var needsReauth: Bool {
        status == "login_required"
    }
}

public struct PlaidLinkTokenResponse: Codable, Equatable, Sendable {
    public let linkToken: String
    public let expiration: String
    public let sessionId: String
    public let mode: String
    public let launchUrl: String
}

public struct PlaidSyncedAccount: Codable, Equatable, Identifiable, Sendable {
    public var id: String { accountId }
    public let accountId: String
    public let itemId: String
    public let partnerRole: PartnerRole
    public let institutionName: String
    public let name: String
    public let officialName: String?
    public let mask: String?
    public let type: String
    public let subtype: String?
    public let currentBalance: Double
    public let availableBalance: Double?
    public let creditLimit: Double?
    public let isoCurrencyCode: String
    public let updatedAt: String

    public var mappedAccountType: AccountType {
        let t = type.lowercased()
        let sub = (subtype ?? "").lowercased()
        let combinedName = "\(sub) \(name) \(officialName ?? "")".lowercased()
        switch t {
        case "credit":
            return .creditCard
        case "loan":
            return .loan
        case "investment":
            if combinedName.contains("cash management") || sub == "cash management" {
                return .checking
            }
            if combinedName.contains("401")
                || combinedName.contains("403")
                || combinedName.contains("457")
                || combinedName.contains("ira")
                || combinedName.contains("roth")
                || combinedName.contains("pension")
                || combinedName.contains("retirement")
                || combinedName.contains("workplace")
                || combinedName.contains("thrift") {
                return .retirement
            }
            return .investment
        case "depository":
            if sub.contains("saving") || sub.contains("money market") || sub.contains("cd") {
                return .savings
            }
            return .checking
        default:
            return .checking
        }
    }

    public var mappedOwnership: AccountOwnership {
        partnerRole == .partnerB ? .partnerB : .partnerA
    }
}

public struct PlaidSyncedTransaction: Codable, Equatable, Identifiable, Sendable {
    public var id: String { transactionId }
    public let transactionId: String
    public let itemId: String
    public let accountId: String
    public let partnerRole: PartnerRole
    public let pendingTransactionId: String?
    public let date: String
    public let name: String
    public let merchantName: String?
    /// Plaid sign convention: positive = spend/outflow, negative = refund/income/credit.
    public let amount: Double
    public let pending: Bool
    public let categoryPrimary: String?
    public let categoryDetailed: String?
}

public struct PlaidSyncedHolding: Codable, Equatable, Identifiable, Sendable {
    public var id: String { holdingKey }
    public let holdingKey: String
    public let itemId: String
    public let accountId: String
    public let partnerRole: PartnerRole
    public let securityId: String
    public let symbol: String
    public let name: String
    public let securityType: String?
    public let securitySubtype: String?
    public let quantity: Double
    public let institutionPrice: Double
    public let institutionValue: Double
    /// Plaid reports total cost basis across all shares (not per-share).
    public let costBasis: Double?
    public let isoCurrencyCode: String
    public let updatedAt: String

    public init(
        holdingKey: String,
        itemId: String,
        accountId: String,
        partnerRole: PartnerRole,
        securityId: String,
        symbol: String,
        name: String,
        securityType: String? = nil,
        securitySubtype: String? = nil,
        quantity: Double,
        institutionPrice: Double,
        institutionValue: Double,
        costBasis: Double? = nil,
        isoCurrencyCode: String = "USD",
        updatedAt: String = ""
    ) {
        self.holdingKey = holdingKey
        self.itemId = itemId
        self.accountId = accountId
        self.partnerRole = partnerRole
        self.securityId = securityId
        self.symbol = symbol
        self.name = name
        self.securityType = securityType
        self.securitySubtype = securitySubtype
        self.quantity = quantity
        self.institutionPrice = institutionPrice
        self.institutionValue = institutionValue
        self.costBasis = costBasis
        self.isoCurrencyCode = isoCurrencyCode
        self.updatedAt = updatedAt
    }

    public var mappedAssetClass: AssetClass {
        let sym = symbol.uppercased()
        let combined = "\(securityType ?? "") \(securitySubtype ?? "") \(name)".lowercased()
        let cashTickers: Set<String> = ["SPAXX", "FDRXX", "FCASH", "FZFXX", "SPRXX", "VMFXX", "VFMXX", "SWVXX", "USD", "CASH"]
        if cashTickers.contains(sym)
            || combined.contains("money market")
            || combined.contains("cash")
            || combined.contains("sweep")
            || combined.contains("treasury bill") {
            return .cash
        }
        if combined.contains("crypto") || sym == "BTC" || sym == "ETH" || sym == "IBIT" || sym == "FBTC" {
            return .crypto
        }
        if combined.contains("real estate") || combined.contains("reit") || sym == "VNQ" || sym == "FSRNX" {
            return .realEstate
        }
        if combined.contains("fixed income")
            || combined.contains("bond")
            || combined.contains("treasury")
            || sym == "BND"
            || sym == "AGG"
            || sym == "FXNAX"
            || sym == "FTBFX" {
            return .bonds
        }
        if combined.contains("international")
            || combined.contains("emerging")
            || combined.contains("global ex")
            || combined.contains("non-u.s.")
            || sym == "VXUS"
            || sym == "FSPSX"
            || sym == "FTIHX"
            || sym == "FZILX"
            || sym == "IXUS"
            || sym == "VEA"
            || sym == "VWO" {
            return .intlEquity
        }
        return .usEquity
    }
}

public struct PlaidFeedPayload: Codable, Equatable, Sendable {
    public let items: [PlaidLinkedItemSummary]
    public let usedTrialSlots: Int
    public let maxTrialSlots: Int
    public let accounts: [PlaidSyncedAccount]
    public let transactions: [PlaidSyncedTransaction]
    public let removedTransactionIds: [String]
    public let holdings: [PlaidSyncedHolding]

    public init(
        items: [PlaidLinkedItemSummary] = [],
        usedTrialSlots: Int = 0,
        maxTrialSlots: Int = 10,
        accounts: [PlaidSyncedAccount] = [],
        transactions: [PlaidSyncedTransaction] = [],
        removedTransactionIds: [String] = [],
        holdings: [PlaidSyncedHolding] = []
    ) {
        self.items = items
        self.usedTrialSlots = usedTrialSlots
        self.maxTrialSlots = maxTrialSlots
        self.accounts = accounts
        self.transactions = transactions
        self.removedTransactionIds = removedTransactionIds
        self.holdings = holdings
    }

    private enum CodingKeys: String, CodingKey {
        case items, usedTrialSlots, maxTrialSlots, accounts, transactions, removedTransactionIds, holdings
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.items = try c.decodeIfPresent([PlaidLinkedItemSummary].self, forKey: .items) ?? []
        self.usedTrialSlots = try c.decodeIfPresent(Int.self, forKey: .usedTrialSlots) ?? 0
        self.maxTrialSlots = try c.decodeIfPresent(Int.self, forKey: .maxTrialSlots) ?? 10
        self.accounts = try c.decodeIfPresent([PlaidSyncedAccount].self, forKey: .accounts) ?? []
        self.transactions = try c.decodeIfPresent([PlaidSyncedTransaction].self, forKey: .transactions) ?? []
        self.removedTransactionIds = try c.decodeIfPresent([String].self, forKey: .removedTransactionIds) ?? []
        self.holdings = try c.decodeIfPresent([PlaidSyncedHolding].self, forKey: .holdings) ?? []
    }
}

public enum CloudflareBackendError: LocalizedError, Equatable, Sendable {
    case invalidBaseURL
    case invalidResponse
    case serverError(status: Int, code: String?, message: String)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "Enter a valid Cloudflare Worker URL (e.g. https://duet-sync.yourname.workers.dev)."
        case .invalidResponse:
            return "Unexpected response from Duet sync server."
        case .serverError(_, _, let message):
            return message
        }
    }
}

private struct WorkerErrorEnvelope: Decodable {
    let error: String?
    let code: String?
    let version: Int?
    let workspace: DuetWorkspaceData?
}

/// Pure Foundation HTTP client for Duet's Cloudflare Workers + D1 backend (Two-Phone Sync + Plaid).
public final class CloudflareBackendClient: Sendable {
    public let baseURL: URL
    private let session: URLSession

    public init(baseURL: URL, session: URLSession = .shared) {
        // Strip trailing slash for predictable path joins
        var trimmed = baseURL.absoluteString
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        self.baseURL = URL(string: trimmed) ?? baseURL
        self.session = session
    }

    public static func normalizedURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: withScheme),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    private func makeEncoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    private func makeDecoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    private func request(
        method: String,
        path: String,
        token: String? = nil,
        body: Data? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: "\(baseURL.absoluteString)\(path)") else {
            throw CloudflareBackendError.invalidBaseURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw CloudflareBackendError.invalidResponse
        }
        return (data, http)
    }

    private func decodeOrThrow<T: Decodable>(_ type: T.Type, data: Data, http: HTTPURLResponse) throws -> T {
        let decoder = makeDecoder()
        if (200..<300).contains(http.statusCode) {
            return try decoder.decode(T.self, from: data)
        }
        let errEnv = try? decoder.decode(WorkerErrorEnvelope.self, from: data)
        throw CloudflareBackendError.serverError(
            status: http.statusCode,
            code: errEnv?.code,
            message: errEnv?.error ?? "Server returned HTTP \(http.statusCode)"
        )
    }

    // MARK: - Health & Household Pairing

    public func checkHealth() async throws -> CloudflareHealthResponse {
        let (data, http) = try await request(method: "GET", path: "/health")
        return try decodeOrThrow(CloudflareHealthResponse.self, data: data, http: http)
    }

    public func createHousehold(signupSecret: String? = nil) async throws -> HouseholdPairingResponse {
        var payload: [String: String] = [:]
        if let signupSecret, !signupSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            payload["signupSecret"] = signupSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, http) = try await request(method: "POST", path: "/api/households", body: body)
        return try decodeOrThrow(HouseholdPairingResponse.self, data: data, http: http)
    }

    public func joinHousehold(inviteCode: String) async throws -> HouseholdPairingResponse {
        let body = try JSONSerialization.data(withJSONObject: [
            "inviteCode": inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
        ])
        let (data, http) = try await request(method: "POST", path: "/api/households/join", body: body)
        return try decodeOrThrow(HouseholdPairingResponse.self, data: data, http: http)
    }

    // MARK: - Two-Phone Workspace Sync

    public func fetchWorkspace(token: String) async throws -> RemoteWorkspaceEnvelope {
        let (data, http) = try await request(method: "GET", path: "/api/sync/workspace", token: token)
        return try decodeOrThrow(RemoteWorkspaceEnvelope.self, data: data, http: http)
    }

    public func pushWorkspace(
        token: String,
        baseVersion: Int,
        workspace: DuetWorkspaceData
    ) async throws -> WorkspacePushResult {
        struct PushBody: Encodable {
            let baseVersion: Int
            let workspace: DuetWorkspaceData
        }
        struct PushOK: Decodable {
            let version: Int
            let updatedAt: String
        }

        let body = try makeEncoder().encode(PushBody(baseVersion: baseVersion, workspace: workspace))
        let (data, http) = try await request(method: "PUT", path: "/api/sync/workspace", token: token, body: body)
        let decoder = makeDecoder()

        if http.statusCode == 409 {
            let conflict = try? decoder.decode(WorkerErrorEnvelope.self, from: data)
            return .conflict(version: conflict?.version ?? baseVersion, remoteWorkspace: conflict?.workspace)
        }

        let saved = try decodeOrThrow(PushOK.self, data: data, http: http)
        return .saved(version: saved.version, updatedAt: saved.updatedAt)
    }

    // MARK: - Plaid Proxy

    public func fetchPlaidFeed(token: String) async throws -> PlaidFeedPayload {
        let (data, http) = try await request(method: "GET", path: "/api/plaid/feed", token: token)
        return try decodeOrThrow(PlaidFeedPayload.self, data: data, http: http)
    }

    public func createPlaidLinkToken(
        token: String,
        partnerRole: PartnerRole,
        updateItemId: String? = nil
    ) async throws -> PlaidLinkTokenResponse {
        var payload: [String: String] = ["partnerRole": partnerRole.rawValue]
        if let updateItemId, !updateItemId.isEmpty {
            payload["itemId"] = updateItemId
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, http) = try await request(method: "POST", path: "/api/plaid/link-token", token: token, body: body)
        return try decodeOrThrow(PlaidLinkTokenResponse.self, data: data, http: http)
    }

    public func exchangePlaidPublicToken(
        token: String,
        publicToken: String,
        partnerRole: PartnerRole,
        institutionId: String,
        institutionName: String
    ) async throws -> PlaidFeedPayload {
        let body = try JSONSerialization.data(withJSONObject: [
            "publicToken": publicToken,
            "partnerRole": partnerRole.rawValue,
            "institutionId": institutionId,
            "institutionName": institutionName
        ])
        let (data, http) = try await request(method: "POST", path: "/api/plaid/exchange", token: token, body: body)
        return try decodeOrThrow(PlaidFeedPayload.self, data: data, http: http)
    }

    public func syncPlaidNow(token: String, itemId: String? = nil) async throws -> PlaidFeedPayload {
        var payload: [String: String] = [:]
        if let itemId, !itemId.isEmpty {
            payload["itemId"] = itemId
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, http) = try await request(method: "POST", path: "/api/plaid/sync", token: token, body: body)
        return try decodeOrThrow(PlaidFeedPayload.self, data: data, http: http)
    }
}
