import Foundation
import Observation
import DuetCore
#if canImport(UserNotifications)
import UserNotifications
#endif
#if canImport(BackgroundTasks)
import BackgroundTasks
#endif

/// Represents the current iOS notification permission state in a platform-neutral way.
public enum NotificationPermissionState: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case unavailable
}

#if canImport(UserNotifications)
private final class NotificationCenterDelegateBridge: NSObject, UNUserNotificationCenterDelegate {
    var onSelectDestination: (@MainActor @Sendable (DuetNotificationDestination) -> Void)?

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let raw = response.notification.request.content.userInfo["destination"] as? String,
           let destination = DuetNotificationDestination(rawValue: raw) {
            let callback = onSelectDestination
            Task { @MainActor in
                callback?(destination)
            }
        }
        completionHandler()
    }
}
#endif

/// Coordinates iOS `BGAppRefreshTask` registration before app launch finishes so periodic
/// background syncs can deliver Partner Update and Bank Reconnect alerts on free Personal Teams.
public enum DuetBackgroundRefreshCoordinator {
    public static let taskIdentifier = "com.duetmoney.duet.refresh"

    @MainActor
    public static var liveRefreshHandler: (() async -> Bool)?

    private static var isRegistered = false

    public static func registerIfNeeded() {
        #if canImport(BackgroundTasks)
        guard !isRegistered else { return }
        isRegistered = true

        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: taskIdentifier,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            scheduleNextRefresh()

            let work = Task { @MainActor in
                let success = await runBackgroundRefresh()
                refreshTask.setTaskCompleted(success: success)
            }

            refreshTask.expirationHandler = {
                work.cancel()
            }
        }
        #endif
    }

    public static func scheduleNextRefresh(minimumIntervalSeconds: TimeInterval = 60 * 60) {
        #if canImport(BackgroundTasks)
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: minimumIntervalSeconds)
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }

    @MainActor
    private static func runBackgroundRefresh() async -> Bool {
        if let liveHandler = liveRefreshHandler {
            return await liveHandler()
        }

        // Cold background launch fallback (when SwiftUI views have not mounted yet):
        // hydrate the same Documents store, Keychain sync token, and notification preferences.
        let model = DuetAppModel()
        let sync = BackendSyncManager()
        let notifications = NotificationManager(installDelegate: false)

        guard notifications.preferences.isEnabled else {
            return true
        }

        sync.onRemoteWorkspaceMerged = { before, after in
            notifications.handleRemoteWorkspaceMerge(before: before, after: after)
        }
        sync.onPlaidItemsUpdated = { items, activeRole in
            notifications.handlePlaidItemsUpdate(items: items, activeRole: activeRole)
        }

        var synced = true
        if sync.isConfigured {
            synced = await sync.syncAll(
                model: model,
                forcePush: false,
                silent: true,
                includePlaidFeed: true
            )
        }
        guard !Task.isCancelled else { return false }
        await notifications.rescheduleAll(workspace: model.data)
        return synced
    }
}

/// Manages device-local notification preferences, permission prompts, calendar reminders,
/// sync-triggered partner/bank alerts, and notification tap deep-linking.
@MainActor
@Observable
public final class NotificationManager {
    private static let preferencesKey = "com.duetmoney.notificationPreferences.v1"
    private static let notifiedReauthItemsKey = "com.duetmoney.notifiedReauthItemIds.v1"

    public var preferences: DuetNotificationPreferences {
        didSet {
            savePreferences()
        }
    }

    public private(set) var permissionState: NotificationPermissionState = .notDetermined
    public var isRequestingPermission: Bool = false
    public var setupStatusMessage: String?
    public var needsSystemSettingsForNotifications: Bool = false
    public var pendingDestination: DuetNotificationDestination?

    private var notifiedReauthItemIds: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(notifiedReauthItemIds).sorted(), forKey: Self.notifiedReauthItemsKey)
        }
    }

    private var debouncedRescheduleTask: Task<Void, Never>?

    #if canImport(UserNotifications)
    private let delegateBridge = NotificationCenterDelegateBridge()
    #endif

    public init(installDelegate: Bool = true) {
        if let rawData = UserDefaults.standard.data(forKey: Self.preferencesKey),
           let decoded = try? JSONDecoder().decode(DuetNotificationPreferences.self, from: rawData) {
            self.preferences = decoded
        } else {
            self.preferences = DuetNotificationPreferences()
        }

        let savedIds = UserDefaults.standard.stringArray(forKey: Self.notifiedReauthItemsKey) ?? []
        self.notifiedReauthItemIds = Set(savedIds)

        #if canImport(UserNotifications)
        if installDelegate {
            delegateBridge.onSelectDestination = { [weak self] destination in
                self?.pendingDestination = destination
            }
            UNUserNotificationCenter.current().delegate = delegateBridge
        }
        #endif

        Task {
            await refreshAuthorizationStatus()
        }
    }

    // MARK: - Persistence

    private func savePreferences() {
        if let encoded = try? JSONEncoder().encode(preferences) {
            UserDefaults.standard.set(encoded, forKey: Self.preferencesKey)
        }
    }

    // MARK: - Permission Management (mirrors SecurityLockManager)

    public func refreshAuthorizationStatus() async {
        #if canImport(UserNotifications)
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            permissionState = .authorized
            needsSystemSettingsForNotifications = false
            setupStatusMessage = nil
        case .denied:
            permissionState = .denied
            if preferences.isEnabled {
                preferences.isEnabled = false
                await cancelScheduledReminders()
            }
        case .notDetermined:
            permissionState = .notDetermined
        @unknown default:
            permissionState = .unavailable
        }
        #else
        permissionState = .unavailable
        #endif
    }

    /// Requests iOS notification authorization before allowing alerts to be turned on.
    /// Returns `true` only if permission is granted and notifications were activated.
    @discardableResult
    public func requestEnableNotifications(workspace: DuetWorkspaceData) async -> Bool {
        guard !isRequestingPermission else { return false }
        isRequestingPermission = true
        setupStatusMessage = nil
        needsSystemSettingsForNotifications = false
        defer { isRequestingPermission = false }

        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            permissionState = .authorized
            preferences.isEnabled = true
            await rescheduleAll(workspace: workspace)
            DuetBackgroundRefreshCoordinator.scheduleNextRefresh()
            DuetHaptics.success()
            return true

        case .denied:
            permissionState = .denied
            preferences.isEnabled = false
            setupStatusMessage = "Notifications are turned off for Duet. Enable them in iOS Settings first."
            needsSystemSettingsForNotifications = true
            DuetHaptics.warning()
            return false

        case .notDetermined:
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                if granted {
                    permissionState = .authorized
                    preferences.isEnabled = true
                    await rescheduleAll(workspace: workspace)
                    DuetBackgroundRefreshCoordinator.scheduleNextRefresh()
                    DuetHaptics.success()
                    return true
                } else {
                    permissionState = .denied
                    preferences.isEnabled = false
                    setupStatusMessage = "Notification permission was denied. Enable notifications for Duet in iOS Settings anytime."
                    needsSystemSettingsForNotifications = true
                    DuetHaptics.warning()
                    return false
                }
            } catch {
                preferences.isEnabled = false
                setupStatusMessage = error.localizedDescription
                DuetHaptics.warning()
                return false
            }

        @unknown default:
            permissionState = .unavailable
            preferences.isEnabled = false
            return false
        }
        #else
        permissionState = .unavailable
        preferences.isEnabled = false
        setupStatusMessage = "Notifications are unavailable on this platform."
        return false
        #endif
    }

    public func disableNotifications() {
        preferences.isEnabled = false
        setupStatusMessage = nil
        needsSystemSettingsForNotifications = false
        debouncedRescheduleTask?.cancel()
        Task {
            await cancelScheduledReminders()
        }
    }

    public func clearSetupMessage() {
        setupStatusMessage = nil
        needsSystemSettingsForNotifications = false
    }

    // MARK: - Scheduled Reminders (Month-End Settle Up & Upcoming Bills)

    /// Debounced reschedule for rapid workspace edits (e.g., swiping through expenses).
    public func scheduleReschedule(workspace: DuetWorkspaceData) {
        debouncedRescheduleTask?.cancel()
        debouncedRescheduleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.rescheduleAll(workspace: workspace)
        }
    }

    /// Reconciles all pending calendar-scheduled Duet notifications against current preferences & data.
    public func rescheduleAll(workspace: DuetWorkspaceData) async {
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let isAuthorized = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral

        await cancelScheduledReminders()

        guard preferences.isEnabled, isAuthorized else { return }

        let settleUpSpecs = NotificationEngine.settleUpReminders(
            workspace: workspace,
            preferences: preferences
        )
        let billSpecs = NotificationEngine.upcomingBillReminders(
            workspace: workspace,
            preferences: preferences
        )

        for spec in settleUpSpecs + billSpecs {
            let content = UNMutableNotificationContent()
            content.title = spec.title
            content.body = spec.body
            content.sound = .default
            content.userInfo = ["destination": spec.destination.rawValue]

            let trigger = UNCalendarNotificationTrigger(
                dateMatching: spec.fireDateComponents,
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: spec.identifier,
                content: content,
                trigger: trigger
            )
            try? await center.add(request)
        }
        #endif
    }

    private func cancelScheduledReminders() async {
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let managedIds = pending
            .map(\.identifier)
            .filter {
                $0.hasPrefix(NotificationEngine.settleUpIdentifierPrefix)
                    || $0.hasPrefix(NotificationEngine.billIdentifierPrefix)
            }
        if !managedIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: managedIds)
        }
        #endif
    }

    // MARK: - Event-Driven Alerts (Partner Updates & Bank Reconnect)

    public func handleRemoteWorkspaceMerge(before: DuetWorkspaceData, after: DuetWorkspaceData) {
        let specs = NotificationEngine.partnerUpdateNotifications(
            before: before,
            after: after,
            preferences: preferences
        )
        if !specs.isEmpty {
            Task { await deliverImmediate(specs) }
        }
        if preferences.isEnabled {
            scheduleReschedule(workspace: after)
        }
    }

    public func handlePlaidItemsUpdate(items: [PlaidLinkedItemSummary], activeRole: PartnerRole) {
        let eval = NotificationEngine.evaluateBankReconnectNotifications(
            currentItems: items,
            alreadyNotifiedItemIds: notifiedReauthItemIds,
            activeRole: activeRole,
            preferences: preferences
        )
        if eval.updatedNotifiedItemIds != notifiedReauthItemIds {
            notifiedReauthItemIds = eval.updatedNotifiedItemIds
        }
        if !eval.notifications.isEmpty {
            Task { await deliverImmediate(eval.notifications) }
        }
    }

    /// Sends a live preview notification in 3 seconds so the user can verify banners & tap routing.
    @discardableResult
    public func sendTestNotification(workspace: DuetWorkspaceData) async -> Bool {
        if !preferences.isEnabled || permissionState != .authorized {
            let granted = await requestEnableNotifications(workspace: workspace)
            guard granted else { return false }
        }

        #if canImport(UserNotifications)
        let preview = NotificationEngine.testNotificationPreview(workspace: workspace)
        let content = UNMutableNotificationContent()
        content.title = preview.title
        content.body = preview.body
        content.sound = .default
        content.userInfo = ["destination": preview.destination.rawValue]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        let request = UNNotificationRequest(
            identifier: preview.identifier,
            content: content,
            trigger: trigger
        )
        do {
            try await UNUserNotificationCenter.current().add(request)
            DuetHaptics.success()
            return true
        } catch {
            setupStatusMessage = error.localizedDescription
            DuetHaptics.warning()
            return false
        }
        #else
        return false
        #endif
    }

    private func deliverImmediate(_ specs: [ImmediateNotificationSpec]) async {
        #if canImport(UserNotifications)
        guard preferences.isEnabled, !specs.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let isAuthorized = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral
        guard isAuthorized else { return }

        for spec in specs {
            let content = UNMutableNotificationContent()
            content.title = spec.title
            content.body = spec.body
            content.sound = .default
            content.userInfo = ["destination": spec.destination.rawValue]

            let request = UNNotificationRequest(
                identifier: spec.identifier,
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
        #endif
    }

    public func consumePendingDestination() -> DuetNotificationDestination? {
        let dest = pendingDestination
        pendingDestination = nil
        return dest
    }
}
