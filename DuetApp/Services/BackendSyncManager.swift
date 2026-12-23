import Foundation
import Observation
import DuetCore

public enum BackendSyncStatus: Equatable, Sendable {
    case notConfigured
    case ready
    case syncing
    case synced(Date)
    case error(String)

    public var label: String {
        switch self {
        case .notConfigured: return "Not connected"
        case .ready: return "Connected"
        case .syncing: return "Syncing..."
        case .synced(let date):
            return "Synced \(date.formatted(date: .omitted, time: .shortened))"
        case .error(let message):
            return message
        }
    }
}

/// Coordinates Cloudflare Workers + D1 Two-Phone Sync and live Plaid bank syncing.
/// Requires zero paid Apple Developer capabilities (works on free Personal Teams over standard HTTPS).
@MainActor
@Observable
public final class BackendSyncManager {
    private static let workerURLKey = "com.duetmoney.cloudflareWorkerURL"
    private static let inviteCodeKey = "com.duetmoney.householdInviteCode"
    private static let remoteVersionKey = "com.duetmoney.remoteWorkspaceVersion"
    private static let keychainTokenKey = "householdSyncToken"

    public var workerURLString: String {
        didSet {
            UserDefaults.standard.set(workerURLString, forKey: Self.workerURLKey)
        }
    }
    public var inviteCode: String? {
        didSet {
            if let inviteCode {
                UserDefaults.standard.set(inviteCode, forKey: Self.inviteCodeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.inviteCodeKey)
            }
        }
    }
    public var remoteVersion: Int {
        didSet {
            UserDefaults.standard.set(remoteVersion, forKey: Self.remoteVersionKey)
        }
    }

    public private(set) var hasSyncToken: Bool
    public var status: BackendSyncStatus = .notConfigured
    public var lastSyncedAt: Date?
    public var lastHealth: CloudflareHealthResponse?

    // Plaid state
    public var plaidItems: [PlaidLinkedItemSummary] = []
    public var usedTrialSlots: Int = 0
    public var maxTrialSlots: Int = 10
    public var isPlaidBusy: Bool = false
    public var lastPlaidError: String?
    public var pendingSettlementHints: [PotentialSettlementHint] = []

    private let authPresenter = PlaidWebAuthPresenter()
    private var debouncedSyncTask: Task<Void, Never>?

    public init() {
        let savedURL = UserDefaults.standard.string(forKey: Self.workerURLKey) ?? ""
        let savedInvite = UserDefaults.standard.string(forKey: Self.inviteCodeKey)
        let savedVersion = UserDefaults.standard.integer(forKey: Self.remoteVersionKey)
        let savedToken = KeychainStore.load(forKey: Self.keychainTokenKey)

        self.workerURLString = savedURL
        self.inviteCode = savedInvite
        self.remoteVersion = savedVersion
        self.hasSyncToken = (savedToken != nil && !savedToken!.isEmpty)
        self.status = (self.hasSyncToken && CloudflareBackendClient.normalizedURL(from: savedURL) != nil)
            ? .ready
            : .notConfigured
    }

    public var isConfigured: Bool {
        hasSyncToken && CloudflareBackendClient.normalizedURL(from: workerURLString) != nil
    }

    private func makeClient(overrideURL: String? = nil) throws -> CloudflareBackendClient {
        let raw = overrideURL ?? workerURLString
        guard let url = CloudflareBackendClient.normalizedURL(from: raw) else {
            throw CloudflareBackendError.invalidBaseURL
        }
        return CloudflareBackendClient(baseURL: url)
    }

    private func currentToken() -> String? {
        KeychainStore.load(forKey: Self.keychainTokenKey)
    }

    // MARK: - Health & Household Pairing

    public func testConnection(urlString: String) async throws -> CloudflareHealthResponse {
        let client = try makeClient(overrideURL: urlString)
        let health = try await client.checkHealth()
        self.workerURLString = client.baseURL.absoluteString
        self.lastHealth = health
        self.maxTrialSlots = health.maxTrialSlots
        return health
    }

    public func createHousehold(urlString: String, signupSecret: String?, model: DuetAppModel) async throws {
        let client = try makeClient(overrideURL: urlString)
        status = .syncing
        do {
            let created = try await client.createHousehold(signupSecret: signupSecret)
            workerURLString = client.baseURL.absoluteString
            KeychainStore.save(created.syncToken, forKey: Self.keychainTokenKey)
            hasSyncToken = true
            inviteCode = created.inviteCode
            remoteVersion = 0

            // Immediately push this phone's current household workspace to D1
            await syncAll(model: model)
        } catch {
            status = .error(error.localizedDescription)
            throw error
        }
    }

    public func joinHousehold(urlString: String, inviteCode rawCode: String, model: DuetAppModel) async throws {
        let client = try makeClient(overrideURL: urlString)
        status = .syncing
        do {
            let joined = try await client.joinHousehold(inviteCode: rawCode)
            workerURLString = client.baseURL.absoluteString
            KeychainStore.save(joined.syncToken, forKey: Self.keychainTokenKey)
            hasSyncToken = true
            inviteCode = joined.inviteCode
            remoteVersion = 0

            await syncAll(model: model)
        } catch {
            status = .error(error.localizedDescription)
            throw error
        }
    }

    public func disconnectHousehold() {
        debouncedSyncTask?.cancel()
        KeychainStore.delete(forKey: Self.keychainTokenKey)
        hasSyncToken = false
        inviteCode = nil
        remoteVersion = 0
        plaidItems = []
        usedTrialSlots = 0
        pendingSettlementHints = []
        lastPlaidError = nil
        status = .notConfigured
    }

    // MARK: - Two-Phone Workspace Sync + Cached Plaid Feed Refresh

    /// Schedules a gentle debounced background sync after local swipes/edits so partner's phone stays fresh.
    public func scheduleBackgroundSync(model: DuetAppModel) {
        guard isConfigured else { return }
        debouncedSyncTask?.cancel()
        debouncedSyncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            await self?.syncAll(model: model)
        }
    }

    /// Pulls remote workspace + merges via WorkspaceMerger, pushes cleanly (retrying once on 409 conflict),
    /// and pulls the latest cached Plaid feed from Cloudflare D1.
    public func syncAll(model: DuetAppModel) async {
        guard isConfigured, let token = currentToken() else {
            status = .notConfigured
            return
        }

        status = .syncing
        do {
            let client = try makeClient()

            // 1. Pull remote workspace and merge cleanly
            let envelope = try await client.fetchWorkspace(token: token)
            if let code = envelope.inviteCode, !code.isEmpty {
                inviteCode = code
            }
            var baseVersion = envelope.version
            if let remoteWorkspace = envelope.workspace {
                model.mergeRemoteWorkspace(remoteWorkspace)
            }

            // 2. Pull cached Plaid webhook/cron feed into local store before pushing merged state
            if let feed = try? await client.fetchPlaidFeed(token: token) {
                applyPlaidFeed(feed, to: model, showToastOnChanges: false)
            }

            // 3. Push merged workspace with optimistic concurrency control
            let pushResult = try await client.pushWorkspace(
                token: token,
                baseVersion: baseVersion,
                workspace: model.data
            )
            switch pushResult {
            case .saved(let newVersion, _):
                remoteVersion = newVersion
            case .conflict(let latestVersion, let latestRemote):
                if let latestRemote {
                    model.mergeRemoteWorkspace(latestRemote)
                }
                baseVersion = latestVersion
                if case .saved(let resolvedVersion, _) = try await client.pushWorkspace(
                    token: token,
                    baseVersion: baseVersion,
                    workspace: model.data
                ) {
                    remoteVersion = resolvedVersion
                }
            }

            let now = Date()
            lastSyncedAt = now
            status = .synced(now)
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    // MARK: - Live Plaid Link (via ASWebAuthenticationSession) & Bank Sync

    public func connectPlaidBank(
        for partnerRole: PartnerRole,
        updateItemId: String? = nil,
        model: DuetAppModel
    ) async {
        guard isConfigured, let token = currentToken() else {
            lastPlaidError = "Connect your Cloudflare Sync server in Settings first."
            return
        }

        isPlaidBusy = true
        lastPlaidError = nil
        defer { isPlaidBusy = false }

        do {
            let client = try makeClient()
            let tokenResp = try await client.createPlaidLinkToken(
                token: token,
                partnerRole: partnerRole,
                updateItemId: updateItemId
            )

            guard let launchURL = URL(string: tokenResp.launchUrl) else {
                lastPlaidError = "Invalid Plaid Link launch URL."
                return
            }

            let authResult = await authPresenter.present(launchURL: launchURL)
            switch authResult {
            case .cancelled:
                return
            case .failed(let message):
                lastPlaidError = message
                return
            case .success(let publicToken, let instId, let instName, let role, let mode, let itemId):
                let feed: PlaidFeedPayload
                if mode == "update" {
                    feed = try await client.syncPlaidNow(token: token, itemId: itemId)
                    model.showToast("Reconnected \(instName)")
                } else {
                    feed = try await client.exchangePlaidPublicToken(
                        token: token,
                        publicToken: publicToken,
                        partnerRole: role,
                        institutionId: instId,
                        institutionName: instName
                    )
                    model.showToast("Linked \(instName)")
                }
                applyPlaidFeed(feed, to: model, showToastOnChanges: true)
                await syncAll(model: model)
                DuetHaptics.success()
            }
        } catch {
            lastPlaidError = error.localizedDescription
        }
    }

    public func syncAllPlaidBanks(model: DuetAppModel) async {
        guard isConfigured, let token = currentToken() else {
            lastPlaidError = "Connect your Cloudflare Sync server in Settings first."
            return
        }

        isPlaidBusy = true
        lastPlaidError = nil
        defer { isPlaidBusy = false }

        do {
            let client = try makeClient()
            let feed = try await client.syncPlaidNow(token: token)
            applyPlaidFeed(feed, to: model, showToastOnChanges: true)
            await syncAll(model: model)
            DuetHaptics.success()
        } catch {
            lastPlaidError = error.localizedDescription
        }
    }

    public func acceptSettlementHint(_ hint: PotentialSettlementHint, model: DuetAppModel) {
        model.convertTransactionToSettlement(hint: hint)
        pendingSettlementHints.removeAll { $0.id == hint.id }
        scheduleBackgroundSync(model: model)
    }

    public func dismissSettlementHint(id: UUID) {
        pendingSettlementHints.removeAll { $0.id == id }
    }

    private func applyPlaidFeed(_ feed: PlaidFeedPayload, to model: DuetAppModel, showToastOnChanges: Bool) {
        plaidItems = feed.items
        usedTrialSlots = feed.usedTrialSlots
        maxTrialSlots = feed.maxTrialSlots

        let report = model.ingestPlaidFeed(feed, showToastSummary: showToastOnChanges)
        for hint in report.potentialSettlementHints where !pendingSettlementHints.contains(where: { $0.id == hint.id }) {
            pendingSettlementHints.append(hint)
        }
    }
}
