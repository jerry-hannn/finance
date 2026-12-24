import SwiftUI
import DuetCore
#if canImport(UIKit) && canImport(CloudKit)
import UIKit
import CloudKit

@MainActor
enum DuetCloudShareInbox {
    static var pendingMetadata: CKShare.Metadata?
}

final class DuetAppDelegate: NSObject, UIApplicationDelegate {
    var onAcceptCloudKitShare: ((CKShare.Metadata) -> Void)?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        DuetBackgroundRefreshCoordinator.registerIfNeeded()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(
            name: connectingSceneSession.configuration.name,
            sessionRole: connectingSceneSession.role
        )
        config.delegateClass = DuetSceneDelegate.self
        return config
    }

    func application(
        _ application: UIApplication,
        userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        onAcceptCloudKitShare?(cloudKitShareMetadata)
    }
}

final class DuetSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            Task { @MainActor in
                DuetCloudShareInbox.pendingMetadata = metadata
                NotificationCenter.default.post(
                    name: .duetAcceptedCloudKitShare,
                    object: metadata
                )
            }
        }
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        NotificationCenter.default.post(
            name: .duetAcceptedCloudKitShare,
            object: cloudKitShareMetadata
        )
    }
}

extension Notification.Name {
    static let duetAcceptedCloudKitShare = Notification.Name("com.duetmoney.acceptedCloudKitShare")
}
#endif

@main
struct DuetApp: App {
    #if canImport(UIKit) && canImport(CloudKit)
    @UIApplicationDelegateAdaptor(DuetAppDelegate.self) private var appDelegate
    #endif
    @Environment(\.scenePhase) private var scenePhase

    @State private var model = DuetAppModel()
    @State private var lockManager = SecurityLockManager()
    @State private var cloudSync = CloudSyncManager()
    @State private var backendSync = BackendSyncManager()
    @State private var notificationManager = NotificationManager()

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootTabView()
                    .environment(model)
                    .environment(lockManager)
                    .environment(cloudSync)
                    .environment(backendSync)
                    .environment(notificationManager)

                // Face ID / Passcode Lock & App-Switcher Privacy Shield
                if lockManager.isLockEnabled && (!lockManager.isUnlocked || (scenePhase != .active && lockManager.shouldShowPrivacyShieldWhenInactive)) {
                    PrivacyLockOverlayView(
                        isUnlocked: lockManager.isUnlocked,
                        biometryName: lockManager.biometryDisplayName,
                        biometryIcon: lockManager.biometryIconName,
                        errorMessage: lockManager.lastAuthError,
                        onUnlock: {
                            Task { await lockManager.authenticate() }
                        }
                    )
                    .transition(.opacity)
                }
            }
            .preferredColorScheme(.dark)
            .onOpenURL { url in
                if url.scheme?.lowercased() == "duet" && url.host?.lowercased() == "plaid-callback" {
                    Task { await backendSync.handlePlaidCallbackURL(url, model: model) }
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .active:
                    model.reloadFromDiskIfNeeded()
                    Task { await notificationManager.refreshAuthorizationStatus() }
                    if lockManager.isLockEnabled && !lockManager.isUnlocked {
                        Task { await lockManager.authenticate() }
                    }
                    if backendSync.isConfigured {
                        if backendSync.awaitingExternalPlaidLink {
                            Task { await backendSync.refreshAfterExternalPlaidLink(model: model) }
                        } else {
                            Task { await backendSync.syncAll(model: model, forcePush: false) }
                        }
                        backendSync.startForegroundPolling(model: model)
                    } else if cloudSync.isSyncEnabled {
                        Task { await cloudSync.syncNow(model: model) }
                    }
                case .background:
                    backendSync.stopForegroundPolling()
                    lockManager.lockIfEnabled()
                    if notificationManager.preferences.isEnabled {
                        DuetBackgroundRefreshCoordinator.scheduleNextRefresh()
                        Task { await notificationManager.rescheduleAll(workspace: model.data) }
                    }
                default:
                    break
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .duetWorkspaceDidChangeExternally)) { _ in
                model.reloadFromDiskIfNeeded()
                if notificationManager.preferences.isEnabled {
                    notificationManager.scheduleReschedule(workspace: model.data)
                }
            }
            .onAppear {
                let syncRef = backendSync
                let modelRef = model
                let notifRef = notificationManager

                model.onLocalMutation = { [weak syncRef, weak modelRef, weak notifRef] in
                    guard let modelRef else { return }
                    syncRef?.scheduleBackgroundSync(model: modelRef)
                    if let notifRef, notifRef.preferences.isEnabled {
                        notifRef.scheduleReschedule(workspace: modelRef.data)
                    }
                }

                backendSync.onRemoteWorkspaceMerged = { [weak notifRef] before, after in
                    notifRef?.handleRemoteWorkspaceMerge(before: before, after: after)
                }

                backendSync.onPlaidItemsUpdated = { [weak notifRef] items, activeRole in
                    notifRef?.handlePlaidItemsUpdate(items: items, activeRole: activeRole)
                }

                DuetBackgroundRefreshCoordinator.liveRefreshHandler = { [weak syncRef, weak modelRef, weak notifRef] in
                    guard let modelRef, let notifRef else { return true }
                    var synced = true
                    if let syncRef, syncRef.isConfigured {
                        synced = await syncRef.syncAll(
                            model: modelRef,
                            forcePush: false,
                            silent: true,
                            includePlaidFeed: true
                        )
                    }
                    guard !Task.isCancelled else { return false }
                    await notifRef.rescheduleAll(workspace: modelRef.data)
                    return synced
                }

                if notificationManager.preferences.isEnabled {
                    Task { await notificationManager.rescheduleAll(workspace: model.data) }
                }

                if backendSync.isConfigured {
                    let shouldForcePush = model.consumeDidMigrateOnLoad()
                    Task { await backendSync.syncAll(model: model, forcePush: shouldForcePush) }
                    backendSync.startForegroundPolling(model: model)
                }
                #if canImport(UIKit) && canImport(CloudKit)
                appDelegate.onAcceptCloudKitShare = { metadata in
                    Task { await cloudSync.acceptShare(metadata: metadata, model: model) }
                }
                if let pending = DuetCloudShareInbox.pendingMetadata {
                    DuetCloudShareInbox.pendingMetadata = nil
                    Task { await cloudSync.acceptShare(metadata: pending, model: model) }
                }
                #endif
            }
            #if canImport(UIKit) && canImport(CloudKit)
            .onReceive(NotificationCenter.default.publisher(for: .duetAcceptedCloudKitShare)) { note in
                if let metadata = note.object as? CKShare.Metadata {
                    DuetCloudShareInbox.pendingMetadata = nil
                    Task { await cloudSync.acceptShare(metadata: metadata, model: model) }
                }
            }
            #endif
        }
    }
}

private struct PrivacyLockOverlayView: View {
    let isUnlocked: Bool
    let biometryName: String
    let biometryIcon: String
    let errorMessage: String?
    let onUnlock: () -> Void

    var body: some View {
        ZStack {
            DuetTheme.canvas.ignoresSafeArea()
            VStack(spacing: 18) {
                Text("duet")
                    .font(.system(size: 34, weight: .bold))
                    .tracking(-0.8)
                    .foregroundStyle(DuetTheme.textPrimary)

                if !isUnlocked {
                    Button(action: onUnlock) {
                        HStack(spacing: 8) {
                            Image(systemName: biometryIcon)
                            Text("Unlock with \(biometryName)")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(DuetTheme.canvas)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(Color.white))
                    }
                    .padding(.top, 8)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }
            }
        }
    }
}

enum DuetTab: Int, CaseIterable, Hashable {
    case home
    case split
    case transactions
    case plan
    case accounts
}

struct RootTabView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(SecurityLockManager.self) private var lockManager
    @Environment(CloudSyncManager.self) private var cloudSync
    @Environment(BackendSyncManager.self) private var backendSync
    @Environment(NotificationManager.self) private var notificationManager

    @State private var selectedTab: DuetTab = .home
    @State private var planSection: PlanView.PlanSection = .budgets
    @State private var showAddTransaction = false
    @State private var showMoneyDate = false
    @State private var showSettings = false
    @State private var showOnboarding = false
    @State private var showBankSyncSheet = false
    @State private var showSettleUpSheet = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                DashboardView(
                    onOpenAddExpense: { showAddTransaction = true },
                    onOpenMoneyDate: { showMoneyDate = true },
                    onOpenSettings: { showSettings = true },
                    onJumpToTab: { selectedTab = $0 }
                )
                .tabItem {
                    Label("Overview", systemImage: "rectangle.grid.2x2")
                }
                .tag(DuetTab.home)

                SplitHubView(onOpenAddExpense: { showAddTransaction = true })
                    .tabItem {
                        Label("Split", systemImage: "arrow.left.arrow.right")
                    }
                    .tag(DuetTab.split)

                TransactionsView(onOpenAddExpense: { showAddTransaction = true })
                    .tabItem {
                        Label("Activity", systemImage: "list.bullet")
                    }
                    .badge(model.unreviewedTransactions.count)
                    .tag(DuetTab.transactions)

                PlanView(selectedSection: $planSection)
                    .tabItem {
                        Label("Plan", systemImage: "chart.bar")
                    }
                    .tag(DuetTab.plan)

                AccountsView()
                    .tabItem {
                        Label("Wealth", systemImage: "building.columns")
                    }
                    .tag(DuetTab.accounts)
            }
            .tint(Color.white)

            if let toast = model.lastToastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.mint)
                    Text(toast)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(DuetTheme.surfaceElevated)
                        .overlay(Capsule().strokeBorder(DuetTheme.borderHighlight, lineWidth: 0.75))
                )
                .shadow(color: Color.black.opacity(0.45), radius: 14, y: 6)
                .padding(.bottom, 64)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            if model.lastToastMessage == toast {
                                model.lastToastMessage = nil
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            if !model.profile.hasCompletedOnboarding {
                showOnboarding = true
            }
            if let pending = notificationManager.consumePendingDestination() {
                routeNotificationDestination(pending)
            }
        }
        .onChange(of: notificationManager.pendingDestination) { _, newValue in
            guard newValue != nil, let destination = notificationManager.consumePendingDestination() else {
                return
            }
            routeNotificationDestination(destination)
        }
        .sheet(isPresented: $showAddTransaction) {
            AddTransactionSheet()
                .environment(model)
        }
        .fullScreenCover(isPresented: $showMoneyDate) {
            MoneyDateView()
                .environment(model)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environment(model)
                .environment(lockManager)
                .environment(backendSync)
                .environment(notificationManager)
        }
        .sheet(isPresented: $showBankSyncSheet) {
            BankSyncSheet()
                .environment(model)
                .environment(backendSync)
        }
        .sheet(isPresented: $showSettleUpSheet) {
            SettleUpSheet()
                .environment(model)
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView(
                isRelaunchFromSettings: false,
                onRequestOpenBankSync: {
                    showOnboarding = false
                    selectedTab = .accounts
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showBankSyncSheet = true
                    }
                }
            )
            .environment(model)
            .environment(backendSync)
            .environment(lockManager)
        }
    }

    private func routeNotificationDestination(_ destination: DuetNotificationDestination) {
        let hadModalOpen = showSettings || showAddTransaction || showMoneyDate || showBankSyncSheet || showSettleUpSheet
        showSettings = false
        showAddTransaction = false
        showMoneyDate = false
        showBankSyncSheet = false
        showSettleUpSheet = false

        let delay: TimeInterval = hadModalOpen ? 0.35 : 0.05

        switch destination {
        case .settleUp:
            selectedTab = .split
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                showSettleUpSheet = true
            }
        case .splitHub:
            selectedTab = .split
        case .activity:
            selectedTab = .transactions
        case .recurring:
            planSection = .recurring
            selectedTab = .plan
        case .bankSync:
            selectedTab = .accounts
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                showBankSyncSheet = true
            }
        }
    }
}
