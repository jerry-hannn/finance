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
    /// True after launching Plaid Link in Mobile Safari until the bank connection completes or is dismissed.
    public var awaitingExternalPlaidLink: Bool = false
    /// Temporary single-use Plaid Link URL (valid 15 min) so the user can reopen or copy to Mac/browser if desired.
    public var lastPlaidLaunchURL: URL?

    private let authPresenter = PlaidWebAuthPresenter()
    private var debouncedSyncTask: Task<Void, Never>?
    private var foregroundPollTask: Task<Void, Never>?
    private var hasLocalUnsyncedChanges: Bool = false
    private var isSyncInFlight: Bool = false
    private var isHandlingPlaidCallback: Bool = false
    private var plaidItemIdsBeforeLaunch: Set<String> = []
    private var plaidSyncTimestampsBeforeLaunch: [String: String] = [:]

    public var onRemoteWorkspaceMerged: ((_ before: DuetWorkspaceData, _ after: DuetWorkspaceData) -> Void)?
    public var onPlaidItemsUpdated: ((_ items: [PlaidLinkedItemSummary], _ activeRole: PartnerRole) -> Void)?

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
            hasLocalUnsyncedChanges = true

            // Immediately push this phone's household workspace as version 1 in D1
            await syncAll(model: model, forcePush: true)
            startForegroundPolling(model: model)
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
            hasLocalUnsyncedChanges = false

            // Replace this phone's pre-join sample/stub state with the partner's live household!
            let envelope = try await client.fetchWorkspace(token: joined.syncToken)
            if let remoteWorkspace = envelope.workspace {
                model.adoptRemoteWorkspace(remoteWorkspace)
                remoteVersion = envelope.version
            } else {
                remoteVersion = 0
                hasLocalUnsyncedChanges = true
                await syncAll(model: model, forcePush: true)
            }

            if let feed = try? await client.fetchPlaidFeed(token: joined.syncToken) {
                applyPlaidFeed(feed, to: model, showToastOnChanges: false)
            }

            let now = Date()
            lastSyncedAt = now
            status = .synced(now)
            startForegroundPolling(model: model)
        } catch {
            status = .error(error.localizedDescription)
            throw error
        }
    }

    public func disconnectHousehold() {
        debouncedSyncTask?.cancel()
        foregroundPollTask?.cancel()
        KeychainStore.delete(forKey: Self.keychainTokenKey)
        hasSyncToken = false
        hasLocalUnsyncedChanges = false
        inviteCode = nil
        remoteVersion = 0
        plaidItems = []
        usedTrialSlots = 0
        pendingSettlementHints = []
        lastPlaidError = nil
        awaitingExternalPlaidLink = false
        lastPlaidLaunchURL = nil
        status = .notConfigured
    }

    // MARK: - Two-Phone Workspace Sync + Foreground Auto-Polling

    public func startForegroundPolling(model: DuetAppModel) {
        guard isConfigured else { return }
        foregroundPollTask?.cancel()
        foregroundPollTask = Task { [weak self, weak model] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard !Task.isCancelled, let self, let model, self.isConfigured else { break }
                await self.syncAll(model: model, forcePush: false, silent: true)
            }
        }
    }

    public func stopForegroundPolling() {
        foregroundPollTask?.cancel()
        foregroundPollTask = nil
    }

    /// Schedules a quick debounced push after local swipes/edits so partner's phone sees changes within seconds.
    public func scheduleBackgroundSync(model: DuetAppModel) {
        guard isConfigured else { return }
        hasLocalUnsyncedChanges = true
        debouncedSyncTask?.cancel()
        debouncedSyncTask = Task { [weak self, weak model] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self, let model else { return }
            await self.syncAll(model: model, forcePush: true, silent: true)
        }
    }

    /// Pulls remote workspace updates, merges via WorkspaceMerger when remote is newer,
    /// pushes local changes when dirty (retrying once on 409 conflict), and pulls cached Plaid feed.
    @discardableResult
    public func syncAll(
        model: DuetAppModel,
        forcePush: Bool = false,
        silent: Bool = false,
        includePlaidFeed: Bool = false
    ) async -> Bool {
        guard isConfigured, let token = currentToken() else {
            status = .notConfigured
            return false
        }
        guard !isSyncInFlight else { return true }
        isSyncInFlight = true
        defer { isSyncInFlight = false }

        if !silent {
            status = .syncing
        }

        do {
            let client = try makeClient()

            // 1. Check remote workspace version and merge only if remote changed (or first sync)
            let envelope = try await client.fetchWorkspace(token: token)
            if let code = envelope.inviteCode, !code.isEmpty {
                inviteCode = code
            }
            let remoteChanged = (envelope.version > remoteVersion) || (remoteVersion == 0 && envelope.workspace != nil)
            var baseVersion = envelope.version

            if remoteChanged, let remoteWorkspace = envelope.workspace {
                let beforeMerge = model.data
                let hadSyncedBefore = remoteVersion > 0
                model.mergeRemoteWorkspace(remoteWorkspace)
                remoteVersion = envelope.version
                if hadSyncedBefore {
                    onRemoteWorkspaceMerged?(beforeMerge, model.data)
                }
            }

            // 2. Refresh cached Plaid feed on manual sync, remote change, or background refresh
            if !silent || remoteChanged || includePlaidFeed {
                if let feed = try? await client.fetchPlaidFeed(token: token) {
                    applyPlaidFeed(feed, to: model, showToastOnChanges: false)
                }
            }

            // 3. Push only if this phone has local edits, manual Sync Now was pressed, or remote is empty
            let shouldPush = hasLocalUnsyncedChanges || forcePush || envelope.workspace == nil
            if shouldPush {
                let pushResult = try await client.pushWorkspace(
                    token: token,
                    baseVersion: baseVersion,
                    workspace: model.data
                )
                switch pushResult {
                case .saved(let newVersion, _):
                    remoteVersion = newVersion
                    hasLocalUnsyncedChanges = false
                case .conflict(let latestVersion, let latestRemote):
                    if let latestRemote {
                        let beforeMerge = model.data
                        model.mergeRemoteWorkspace(latestRemote)
                        onRemoteWorkspaceMerged?(beforeMerge, model.data)
                    }
                    baseVersion = latestVersion
                    if case .saved(let resolvedVersion, _) = try await client.pushWorkspace(
                        token: token,
                        baseVersion: baseVersion,
                        workspace: model.data
                    ) {
                        remoteVersion = resolvedVersion
                        hasLocalUnsyncedChanges = false
                    }
                }
            }

            let now = Date()
            lastSyncedAt = now
            status = .synced(now)
            return true
        } catch {
            if !silent {
                status = .error(error.localizedDescription)
            }
            return false
        }
    }

    // MARK: - Live Plaid Link (via Mobile Safari for App-to-App OAuth) & Bank Sync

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

            plaidItemIdsBeforeLaunch = Set(plaidItems.map(\.itemId))
            plaidSyncTimestampsBeforeLaunch = Dictionary(
                uniqueKeysWithValues: plaidItems.map { ($0.itemId, $0.lastSyncedAt ?? "") }
            )
            lastPlaidLaunchURL = launchURL
            awaitingExternalPlaidLink = true

            // Launch in Mobile Safari so App-to-App OAuth banks (e.g., Chase) return cleanly to
            // the same Safari browser session instead of stranding an isolated ASWebAuthenticationSession.
            let opened = await authPresenter.openInSafari(launchURL: launchURL)
            if !opened {
                awaitingExternalPlaidLink = false
                lastPlaidError = "Could not open Safari to connect your bank."
            }
        } catch {
            awaitingExternalPlaidLink = false
            lastPlaidError = error.localizedDescription
        }
    }

    public func cancelPendingPlaidLink() {
        awaitingExternalPlaidLink = false
        lastPlaidLaunchURL = nil
        lastPlaidError = nil
    }

    /// Handles returning `duet://plaid-callback?...` deep links from Mobile Safari after Plaid Link completes.
    public func handlePlaidCallbackURL(_ url: URL, model: DuetAppModel) async {
        guard url.scheme?.lowercased() == "duet",
              url.host?.lowercased() == "plaid-callback" else {
            return
        }
        guard !isHandlingPlaidCallback else { return }
        isHandlingPlaidCallback = true
        defer { isHandlingPlaidCallback = false }

        guard isConfigured, let token = currentToken() else {
            awaitingExternalPlaidLink = false
            return
        }

        let result = PlaidWebAuthPresenter.parseCallbackURL(url)
        isPlaidBusy = true
        lastPlaidError = nil
        defer { isPlaidBusy = false }

        do {
            let client = try makeClient()
            switch result {
            case .cancelled:
                awaitingExternalPlaidLink = false
                lastPlaidLaunchURL = nil
                return

            case .failed(let message):
                awaitingExternalPlaidLink = false
                lastPlaidLaunchURL = nil
                lastPlaidError = message
                return

            case .completed(let instName, _, let mode, _):
                // Worker already exchanged public_token & ran initial sync via POST /plaid/complete.
                let feed = try await client.fetchPlaidFeed(token: token)
                applyPlaidFeed(feed, to: model, showToastOnChanges: false)
                model.showToast(mode == "update" ? "Reconnected \(instName)" : "Linked \(instName)")
                awaitingExternalPlaidLink = false
                lastPlaidLaunchURL = nil
                hasLocalUnsyncedChanges = true
                await syncAll(model: model, forcePush: true)
                DuetHaptics.success()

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
                awaitingExternalPlaidLink = false
                lastPlaidLaunchURL = nil
                hasLocalUnsyncedChanges = true
                await syncAll(model: model, forcePush: true)
                DuetHaptics.success()
            }
        } catch {
            awaitingExternalPlaidLink = false
            lastPlaidError = error.localizedDescription
        }
    }

    /// Checks Cloudflare Worker when returning to Duet via the iOS App Switcher after finishing Plaid in Safari (or on Mac).
    public func refreshAfterExternalPlaidLink(model: DuetAppModel, userTriggered: Bool = false) async {
        guard isConfigured, let token = currentToken() else { return }
        guard !isHandlingPlaidCallback else { return }
        isHandlingPlaidCallback = true
        defer { isHandlingPlaidCallback = false }

        if userTriggered {
            isPlaidBusy = true
            lastPlaidError = nil
        }
        defer {
            if userTriggered { isPlaidBusy = false }
        }

        do {
            let client = try makeClient()
            let feed = try await client.fetchPlaidFeed(token: token)
            let newItem = feed.items.first { !plaidItemIdsBeforeLaunch.contains($0.itemId) }
            let updatedItem = feed.items.first { item in
                guard let prevTs = plaidSyncTimestampsBeforeLaunch[item.itemId] else { return false }
                return (item.lastSyncedAt ?? "") != prevTs && !(item.lastSyncedAt ?? "").isEmpty
            }

            applyPlaidFeed(feed, to: model, showToastOnChanges: false)

            if let newItem {
                awaitingExternalPlaidLink = false
                lastPlaidLaunchURL = nil
                model.showToast("Linked \(newItem.institutionName)")
                hasLocalUnsyncedChanges = true
                await syncAll(model: model, forcePush: true)
                DuetHaptics.success()
            } else if let updatedItem {
                awaitingExternalPlaidLink = false
                lastPlaidLaunchURL = nil
                model.showToast("Reconnected \(updatedItem.institutionName)")
                hasLocalUnsyncedChanges = true
                await syncAll(model: model, forcePush: true)
                DuetHaptics.success()
            } else if userTriggered {
                model.showToast("No new bank connection found yet")
            }
        } catch {
            if userTriggered {
                lastPlaidError = error.localizedDescription
            }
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
            hasLocalUnsyncedChanges = true
            await syncAll(model: model, forcePush: true)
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
        onPlaidItemsUpdated?(feed.items, model.profile.activeUserRole)
    }
}
