import SwiftUI
import DuetCore
#if canImport(UIKit)
import UIKit
#endif

/// Modern matte-obsidian Settings hub: clear household & partner cards with labeled editors,
/// instant persistence, visual split ratio bar, Cloudflare sync & Plaid shortcuts, Face ID lock,
/// and re-launchable Setup Wizard.
struct SettingsView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(SecurityLockManager.self) private var lockManager
    @Environment(BackendSyncManager.self) private var backendSync
    @Environment(NotificationManager.self) private var notificationManager
    @Environment(\.dismiss) private var dismiss

    @State private var editingPartnerRole: PartnerRole?
    @State private var showEditHouseholdName = false
    @State private var draftHouseholdName = ""
    @State private var showCloudSync = false
    @State private var showBankSync = false
    @State private var showCSVSheet = false
    @State private var showApplePaySetup = false
    @State private var showBudgetEditor = false
    @State private var showSetupWizard = false
    @State private var showResetAlert = false
    @State private var showFreshStartAlert = false
    @State private var pendingTrackingStartDate: Date?
    @State private var showTrackingStartConfirm = false

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    householdAndPartnersCard
                    splitDefaultsCard
                    syncBanksAndPrivacyCard
                    toolsAndCategoriesCard
                    resetSectionCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .sheet(item: $editingPartnerRole) { role in
                PartnerEditorSheet(role: role)
                    .environment(model)
            }
            .sheet(isPresented: $showCloudSync) {
                CloudSyncView()
                    .environment(model)
                    .environment(backendSync)
            }
            .sheet(isPresented: $showBankSync) {
                BankSyncSheet()
                    .environment(model)
                    .environment(backendSync)
            }
            .sheet(isPresented: $showCSVSheet) {
                CSVImportExportView()
                    .environment(model)
            }
            .sheet(isPresented: $showApplePaySetup) {
                ApplePaySetupView()
                    .environment(model)
            }
            .sheet(isPresented: $showBudgetEditor) {
                BulkBudgetEditorSheet()
                    .environment(model)
            }
            .fullScreenCover(isPresented: $showSetupWizard) {
                OnboardingView(
                    isRelaunchFromSettings: true,
                    onRequestOpenBankSync: {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            showBankSync = true
                        }
                    }
                )
                .environment(model)
                .environment(backendSync)
                .environment(lockManager)
            }
            .alert("Rename Household", isPresented: $showEditHouseholdName) {
                TextField("Household Name", text: $draftHouseholdName)
                Button("Save") {
                    let trimmed = draftHouseholdName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        var updated = model.profile
                        updated.householdName = trimmed
                        model.updateProfile(updated)
                        DuetHaptics.success()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Reload Demo Household?", isPresented: $showResetAlert) {
                Button("Load Demo Data", role: .destructive) {
                    model.resetToDemoData()
                    DuetHaptics.tap()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Replaces current data with the sample Alex & Maya household.")
            }
            .alert("Start Fresh Blank Household?", isPresented: $showFreshStartAlert) {
                Button("Start Fresh", role: .destructive) {
                    model.startFreshHousehold(profile: model.profile, seedStarterAccounts: false)
                    DuetHaptics.success()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Clears sample transactions and accounts so you can link your real banks or log expenses from scratch.")
            }
            .confirmationDialog(
                "Drop transactions before \(pendingTrackingStartDate?.formatted(date: .abbreviated, time: .omitted) ?? "")?",
                isPresented: $showTrackingStartConfirm,
                titleVisibility: .visible
            ) {
                if let cutoff = pendingTrackingStartDate {
                    let count = model.countTransactionsBefore(cutoff)
                    Button("Drop \(count) Older Transaction\(count == 1 ? "" : "s")", role: .destructive) {
                        _ = model.setTrackingStartDate(cutoff, pruneOlderTransactions: true)
                        pendingTrackingStartDate = nil
                        DuetHaptics.medium()
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingTrackingStartDate = nil
                }
            } message: {
                if let cutoff = pendingTrackingStartDate {
                    let count = model.countTransactionsBefore(cutoff)
                    Text("Removes \(count) transaction\(count == 1 ? "" : "s") before \(cutoff.formatted(date: .abbreviated, time: .omitted)) and skips older bank imports going forward. Account balances stay intact, and you can turn this off anytime to re-import history on your next sync.")
                }
            }
        }
    }

    // MARK: - Household & Partners Card

    private var householdAndPartnersCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    PartnerAvatar(partner: model.profile.partnerA, size: 36)
                        .offset(x: -10)
                    PartnerAvatar(partner: model.profile.partnerB, size: 36)
                        .offset(x: 10)
                }
                .frame(width: 60, height: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.profile.householdName)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Couple Household")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }

                Spacer()

                Button {
                    draftHouseholdName = model.profile.householdName
                    showEditHouseholdName = true
                } label: {
                    Image(systemName: "pencil")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DuetTheme.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(DuetTheme.surfaceElevated))
                }
            }

            Divider().overlay(DuetTheme.separator)

            // Read-only device identity (locked during Setup / Join so neither partner can impersonate the other)
            let activePartner = model.profile.partner(for: model.profile.activeUserRole)
            HStack(spacing: 10) {
                Image(systemName: "iphone.gen3")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DuetTheme.mint)
                Text("Signed in on this iPhone as **\(activePartner.name)**")
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textPrimary)
                Spacer()
                Image(systemName: "lock.fill")
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(DuetTheme.surfaceElevated)
            )

            Divider().overlay(DuetTheme.separator)

            VStack(spacing: 10) {
                partnerProfileRow(partner: model.profile.partnerA, role: .partnerA)
                Divider().overlay(DuetTheme.separator)
                partnerProfileRow(partner: model.profile.partnerB, role: .partnerB)
            }
        }
        .duetCard()
    }

    private func partnerProfileRow(partner: Partner, role: PartnerRole) -> some View {
        let venmoText = PaymentLinkBuilder.sanitizedVenmoHandle(partner.venmoHandle).map { "Venmo @\($0)" }
        let incomeText = "\(model.formatWhole(partner.monthlyNetIncome))/mo take-home"
        let subtitle = [venmoText, incomeText].compactMap { $0 }.joined(separator: " · ")

        return Button {
            editingPartnerRole = role
            DuetHaptics.tap()
        } label: {
            HStack(spacing: 12) {
                PartnerAvatar(partner: partner, size: 36)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(partner.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        if model.profile.activeUserRole == role {
                            Text("You")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(DuetTheme.mint)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(DuetTheme.mint.opacity(0.14)))
                        }
                    }
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DuetTheme.textMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Split & Tracking Preferences Card

    private var splitDefaultsCard: some View {
        let monthStart = DateHelpers.startOfMonth()
        let monthStartShort = monthStart.formatted(.dateTime.month(.abbreviated).day())
        let olderCount = model.countTransactionsBefore(monthStart)
        let activeCutoff = model.profile.trackingStartDate

        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Split & Tracking")

            Text("Default Split")
                .font(.caption.weight(.medium))
                .foregroundStyle(DuetTheme.textSecondary)

            Picker("Default Split", selection: Binding(
                get: { model.profile.defaultSplitMode == .personal ? SplitMode.personal : SplitMode.even },
                set: { newMode in
                    var updated = model.profile
                    updated.defaultSplitMode = newMode
                    model.updateProfile(updated)
                    DuetHaptics.tap()
                }
            )) {
                Text("50 / 50").tag(SplitMode.even)
                Text("Solo").tag(SplitMode.personal)
            }
            .pickerStyle(.segmented)

            Divider().overlay(DuetTheme.separator)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    SymbolBadge(systemName: "calendar", tint: DuetTheme.amber, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Start Tracking From")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text(
                            activeCutoff.map {
                                $0.formatted(date: .abbreviated, time: .omitted)
                            } ?? "All history"
                        )
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { activeCutoff != nil },
                        set: { enabled in
                            if enabled {
                                requestTrackingStartDate(monthStart)
                            } else {
                                _ = model.setTrackingStartDate(nil, pruneOlderTransactions: false)
                                DuetHaptics.tap()
                            }
                        }
                    ))
                    .labelsHidden()
                    .tint(DuetTheme.mint)
                }

                if let activeCutoff {
                    HStack(spacing: 10) {
                        DatePicker(
                            "Start Date",
                            selection: Binding(
                                get: { activeCutoff },
                                set: { newDate in
                                    requestTrackingStartDate(newDate)
                                }
                            ),
                            in: ...Date(),
                            displayedComponents: .date
                        )
                        .datePickerStyle(.compact)
                        .labelsHidden()
                        .tint(DuetTheme.mint)

                        Spacer()

                        if DateHelpers.isoDayString(for: activeCutoff) != DateHelpers.isoDayString(for: monthStart) {
                            Button("Use \(monthStartShort)") {
                                requestTrackingStartDate(monthStart)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(DuetTheme.surfaceElevated))
                        }
                    }
                    .padding(.leading, 48)
                } else if olderCount > 0 {
                    Button {
                        requestTrackingStartDate(monthStart)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar.badge.minus")
                                .font(.caption2.weight(.semibold))
                            Text("Drop \(olderCount) Older Than \(monthStartShort)")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(DuetTheme.amber)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(DuetTheme.amber.opacity(0.12)))
                    }
                    .padding(.leading, 48)
                }
            }
        }
        .duetCard()
    }

    private func requestTrackingStartDate(_ date: Date) {
        let olderCount = model.countTransactionsBefore(date)
        if olderCount > 0 {
            pendingTrackingStartDate = date
            showTrackingStartConfirm = true
            DuetHaptics.tap()
        } else {
            _ = model.setTrackingStartDate(date, pruneOlderTransactions: true)
            DuetHaptics.success()
        }
    }

    // MARK: - Sync, Banks & Privacy Card

    private var syncBanksAndPrivacyCard: some View {
        let otherPartner = model.profile.partner(for: model.profile.otherRole(from: model.profile.activeUserRole))
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Sync, Banks & Privacy")

            settingsNavRow(
                icon: "bolt.horizontal.icloud",
                tint: backendSync.isConfigured ? DuetTheme.mint : DuetTheme.textSecondary,
                title: "Two-Phone Sync",
                subtitle: "Shared across both iPhones",
                trailingBadge: backendSync.status.label,
                trailingColor: backendSync.isConfigured ? DuetTheme.mint : DuetTheme.textSecondary
            ) {
                showCloudSync = true
            }

            Divider().overlay(DuetTheme.separator)

            settingsNavRow(
                icon: "building.columns",
                tint: DuetTheme.cyan,
                title: "Connected Banks",
                subtitle: backendSync.plaidItems.isEmpty
                    ? "Link accounts and credit cards"
                    : "\(backendSync.plaidItems.count) connected",
                trailingBadge: backendSync.isConfigured
                    ? "\(backendSync.usedTrialSlots)/\(backendSync.maxTrialSlots)"
                    : "Set up",
                trailingColor: backendSync.isConfigured ? DuetTheme.textPrimary : DuetTheme.textSecondary
            ) {
                showBankSync = true
            }

            Divider().overlay(DuetTheme.separator)

            NavigationLink {
                NotificationsSettingsView()
                    .environment(model)
                    .environment(notificationManager)
            } label: {
                settingsRowContent(
                    icon: notificationManager.preferences.isEnabled ? "bell.badge.fill" : "bell",
                    tint: notificationManager.preferences.isEnabled ? DuetTheme.mint : DuetTheme.textSecondary,
                    title: "Notifications",
                    subtitle: "Settle-up, partner, bills, and banks",
                    trailingBadge: notificationManager.preferences.isEnabled
                        ? "\(notificationManager.preferences.activeAlertCount) active"
                        : "Off",
                    trailingColor: notificationManager.preferences.isEnabled ? DuetTheme.mint : DuetTheme.textMuted
                )
            }
            .buttonStyle(.plain)

            Divider().overlay(DuetTheme.separator)

            // Per-partner Solo Privacy Control (controls ONLY the signed-in partner's Solo expenses)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    SymbolBadge(systemName: "eye.slash.fill", tint: DuetTheme.lilac, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Private Solo Expenses")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("Hide solo details from \(otherPartner.name)")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { model.isMySoloPrivacyEnabled },
                        set: { enabled in
                            model.setMySoloPrivacy(enabled)
                            DuetHaptics.tap()
                        }
                    ))
                    .labelsHidden()
                    .tint(DuetTheme.mint)
                }

                if model.isPartnerSoloPrivacyEnabled {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                        Text("\(otherPartner.name) has Private Solo enabled")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                    .padding(.leading, 48)
                }
            }

            Divider().overlay(DuetTheme.separator)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    SymbolBadge(systemName: lockManager.biometryIconName, tint: DuetTheme.mint, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Require \(lockManager.biometryDisplayName)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("Lock app and hide balances")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { lockManager.isLockEnabled },
                        set: { enabled in
                            if enabled {
                                Task { await lockManager.requestEnableLock() }
                            } else {
                                lockManager.disableLock()
                            }
                        }
                    ))
                    .labelsHidden()
                    .tint(DuetTheme.mint)
                    .disabled(lockManager.isAuthenticating)
                }

                if let statusMessage = lockManager.setupStatusMessage {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(DuetTheme.amber)
                            .fixedSize(horizontal: false, vertical: true)

                        if lockManager.needsSystemSettingsForBiometrics {
                            #if canImport(UIKit)
                            Button {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Text("Open iOS Settings")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(DuetTheme.mint)
                            }
                            #endif
                        }
                    }
                    .padding(.leading, 48)
                }
            }
            .onDisappear {
                lockManager.clearSetupMessage()
            }
        }
        .duetCard()
    }

    // MARK: - Tools & Categories Card

    private var toolsAndCategoriesCard: some View {
        let totalBudget = model.data.budgets.reduce(Decimal(0)) { $0 + $1.monthlyLimit }
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Tools")

            settingsNavRow(
                icon: "chart.bar.xaxis",
                tint: DuetTheme.mint,
                title: "Monthly Budget",
                subtitle: totalBudget > 0
                    ? "\(model.data.budgets.count) categories"
                    : "Set category limits",
                trailingBadge: totalBudget > 0 ? "\(model.formatWhole(totalBudget))/mo" : "Not set",
                trailingColor: totalBudget > 0 ? DuetTheme.textPrimary : DuetTheme.textMuted
            ) {
                showBudgetEditor = true
            }

            Divider().overlay(DuetTheme.separator)

            NavigationLink {
                ManageCategoriesView()
                    .environment(model)
            } label: {
                settingsRowContent(
                    icon: "tag",
                    tint: DuetTheme.lilac,
                    title: "Categories",
                    subtitle: "\(model.data.categories.count) categories",
                    trailingBadge: nil,
                    trailingColor: DuetTheme.textSecondary
                )
            }
            .buttonStyle(.plain)

            Divider().overlay(DuetTheme.separator)

            settingsNavRow(
                icon: "tablecells",
                tint: DuetTheme.cyan,
                title: "Import & Export CSV",
                subtitle: "Statements and backups",
                trailingBadge: nil,
                trailingColor: DuetTheme.textSecondary
            ) {
                showCSVSheet = true
            }

            Divider().overlay(DuetTheme.separator)

            settingsNavRow(
                icon: "wave.3.right",
                tint: DuetTheme.textSecondary,
                title: "Apple Pay Shortcuts",
                subtitle: "Log taps via iOS Shortcuts",
                trailingBadge: "Optional",
                trailingColor: DuetTheme.textMuted
            ) {
                showApplePaySetup = true
            }

            Divider().overlay(DuetTheme.separator)

            settingsNavRow(
                icon: "sparkles",
                tint: Color.white,
                title: "Setup Wizard",
                subtitle: "Create or join a household",
                trailingBadge: nil,
                trailingColor: DuetTheme.textSecondary
            ) {
                showSetupWizard = true
            }
        }
        .duetCard()
    }

    // MARK: - Reset Section

    private var resetSectionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Reset Workspace")

            Button {
                showFreshStartAlert = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "eraser")
                        .font(.subheadline)
                        .foregroundStyle(DuetTheme.textPrimary)
                        .frame(width: 24)
                    Text("Start Fresh Blank Household")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Spacer()
                }
                .padding(.vertical, 4)
            }

            Divider().overlay(DuetTheme.separator)

            Button {
                showResetAlert = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.subheadline)
                        .foregroundStyle(DuetTheme.amber)
                        .frame(width: 24)
                    Text("Reload Sample Demo Data")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.amber)
                    Spacer()
                }
                .padding(.vertical, 4)
            }
        }
        .duetCard()
    }

    // MARK: - Row Helper

    private func settingsNavRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        trailingBadge: String?,
        trailingColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            DuetHaptics.tap()
            action()
        } label: {
            settingsRowContent(
                icon: icon,
                tint: tint,
                title: title,
                subtitle: subtitle,
                trailingBadge: trailingBadge,
                trailingColor: trailingColor
            )
        }
        .buttonStyle(.plain)
    }

    private func settingsRowContent(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        trailingBadge: String?,
        trailingColor: Color
    ) -> some View {
        HStack(spacing: 12) {
            SymbolBadge(systemName: icon, tint: tint, size: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            if let badge = trailingBadge {
                Text(badge)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(trailingColor)
                    .lineLimit(1)
            }

            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(DuetTheme.textMuted)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Focused Partner Profile Editor Sheet

private struct PartnerEditorSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let role: PartnerRole

    @State private var name = ""
    @State private var venmoHandle = ""
    @State private var monthlyIncome = ""

    private var partner: Partner {
        model.profile.partner(for: role)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Avatar preview
                    VStack(spacing: 8) {
                        let previewInitial = String(
                            (name.trimmingCharacters(in: .whitespacesAndNewlines).first ?? "P")
                        ).uppercased()
                        let color = Color(hex: partner.accentHex)
                        ZStack {
                            Circle()
                                .fill(color.opacity(0.18))
                                .overlay(Circle().strokeBorder(color.opacity(0.5), lineWidth: 1))
                            Text(previewInitial)
                                .font(.title.weight(.bold))
                                .foregroundStyle(color)
                        }
                        .frame(width: 64, height: 64)

                        Text(role == .partnerA ? "Partner 1 Profile" : "Partner 2 Profile")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    .padding(.top, 8)

                    // First Name
                    VStack(alignment: .leading, spacing: 8) {
                        Text("FIRST NAME")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DuetTheme.textMuted)
                        TextField("First name", text: $name)
                            .font(.subheadline)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                    }
                    .duetCard()

                    // Venmo Handle
                    VStack(alignment: .leading, spacing: 8) {
                        Text("VENMO USERNAME (OPTIONAL)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DuetTheme.textMuted)
                        TextField("@username", text: $venmoHandle)
                            .font(.subheadline)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                    }
                    .duetCard()

                    // Monthly Take-Home Income
                    VStack(alignment: .leading, spacing: 8) {
                        Text("MONTHLY TAKE-HOME PAY (OPTIONAL)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DuetTheme.textMuted)
                        HStack(spacing: 4) {
                            Text("$")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textMuted)
                            TextField("5000", text: $monthlyIncome)
                                .font(.subheadline.monospacedDigit())
                                .keyboardType(.decimalPad)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                    }
                    .duetCard()
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Edit \(partner.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                name = partner.name
                venmoHandle = partner.venmoHandle ?? ""
                monthlyIncome = "\(partner.monthlyNetIncome)"
            }
        }
    }

    private func save() {
        var updated = model.profile
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = cleanName.isEmpty ? partner.name : cleanName
        let resolvedInitial = String(resolvedName.prefix(1)).uppercased()
        let cleanVenmo = venmoHandle.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedIncome = Decimal(string: monthlyIncome.replacingOccurrences(of: ",", with: "")) ?? partner.monthlyNetIncome

        let oldDefaultHousehold = "\(updated.partnerA.name) & \(updated.partnerB.name)"
        if role == .partnerA {
            updated.partnerA.name = resolvedName
            updated.partnerA.initials = resolvedInitial
            updated.partnerA.venmoHandle = cleanVenmo.isEmpty ? nil : cleanVenmo
            updated.partnerA.monthlyNetIncome = max(0, resolvedIncome)
        } else {
            updated.partnerB.name = resolvedName
            updated.partnerB.initials = resolvedInitial
            updated.partnerB.venmoHandle = cleanVenmo.isEmpty ? nil : cleanVenmo
            updated.partnerB.monthlyNetIncome = max(0, resolvedIncome)
        }
        // Keep default "PartnerA & PartnerB" household title automatically synced if not custom-named
        if updated.householdName == oldDefaultHousehold {
            updated.householdName = "\(updated.partnerA.name) & \(updated.partnerB.name)"
        }
        model.updateProfile(updated)
    }
}
