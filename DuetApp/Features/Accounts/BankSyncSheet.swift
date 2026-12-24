import SwiftUI
import DuetCore
#if canImport(UIKit)
import UIKit
#endif

/// Live Plaid bank connection (via Cloudflare Worker + Mobile Safari for App-to-App OAuth),
/// Trial 9/10 slot monitor, Update Mode reconnection, partner settlement hints, CSV import,
/// optional Apple Pay Shortcuts, and Sandbox demo sync.
struct BankSyncSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(BackendSyncManager.self) private var backendSync
    @Environment(\.dismiss) private var dismiss

    @State private var selectedPlaidPartner: PartnerRole = .partnerA
    @State private var selectedDemoOwnership: AccountOwnership = .joint
    @State private var showCSVImport = false
    @State private var showApplePaySetup = false
    @State private var showBackendSetup = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    livePlaidSection

                    if !backendSync.pendingSettlementHints.isEmpty {
                        settlementHintsCard
                    }

                    Button {
                        showCSVImport = true
                    } label: {
                        HStack(spacing: 12) {
                            SymbolBadge(systemName: "square.and.arrow.down", tint: DuetTheme.cyan, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Import Bank or Fidelity CSV")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("Auto-filters SPAXX sweeps & card autopays")
                                    .font(.caption)
                                    .foregroundStyle(DuetTheme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.textMuted)
                        }
                        .duetCard(padding: 14)
                    }
                    .buttonStyle(.plain)

                    Button {
                        showApplePaySetup = true
                    } label: {
                        HStack(spacing: 12) {
                            SymbolBadge(systemName: "wave.3.right", tint: DuetTheme.textSecondary, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Apple Pay Shortcuts (Optional)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("Instant tap capture before Plaid settles")
                                    .font(.caption)
                                    .foregroundStyle(DuetTheme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.textMuted)
                        }
                        .duetCard(padding: 14)
                    }
                    .buttonStyle(.plain)

                    sandboxDemoSection
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Import & Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            .onAppear {
                selectedPlaidPartner = model.profile.activeUserRole
            }
            .sheet(isPresented: $showCSVImport) {
                CSVImportExportView()
                    .environment(model)
            }
            .sheet(isPresented: $showApplePaySetup) {
                ApplePaySetupView()
                    .environment(model)
            }
            .sheet(isPresented: $showBackendSetup) {
                CloudSyncView()
                    .environment(model)
                    .environment(backendSync)
            }
        }
    }

    // MARK: - Live Plaid via Cloudflare Worker

    private var livePlaidSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel("Live Bank Sync (Plaid)")
                Spacer()
                if backendSync.isConfigured {
                    Text("\(backendSync.usedTrialSlots)/\(backendSync.maxTrialSlots) Trial slots")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(
                            backendSync.usedTrialSlots >= backendSync.maxTrialSlots
                                ? DuetTheme.amber
                                : DuetTheme.mint
                        )
                }
            }

            if !backendSync.isConfigured {
                Text("Connect your free Cloudflare Worker + D1 sync server to link Chase, Bilt, Amex, Capital One, Bank of America, and Fidelity CMAs via Plaid OAuth.")
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    showBackendSetup = true
                } label: {
                    Label("Set Up Cloudflare Sync", systemImage: "bolt.horizontal.icloud")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.canvas)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
                }
            } else {
                // Slot progress bar
                let ratio = backendSync.maxTrialSlots > 0
                    ? min(1.0, Double(backendSync.usedTrialSlots) / Double(backendSync.maxTrialSlots))
                    : 0
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DuetTheme.surfaceElevated)
                        Capsule()
                            .fill(backendSync.usedTrialSlots >= backendSync.maxTrialSlots ? DuetTheme.amber : DuetTheme.mint)
                            .frame(width: max(6, geo.size.width * ratio))
                    }
                }
                .frame(height: 5)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Account Owner")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(DuetTheme.textMuted)
                    Picker("Partner", selection: $selectedPlaidPartner) {
                        Text(model.profile.partnerA.name).tag(PartnerRole.partnerA)
                        Text(model.profile.partnerB.name).tag(PartnerRole.partnerB)
                    }
                    .pickerStyle(.segmented)
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            await backendSync.connectPlaidBank(for: selectedPlaidPartner, model: model)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if backendSync.isPlaidBusy {
                                ProgressView().tint(DuetTheme.canvas)
                            } else {
                                Image(systemName: "plus.circle.fill")
                            }
                            Text("Connect Bank")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.canvas)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
                    }
                    .disabled(backendSync.isPlaidBusy || backendSync.usedTrialSlots >= backendSync.maxTrialSlots)

                    if !backendSync.plaidItems.isEmpty {
                        Button {
                            Task {
                                await backendSync.syncAllPlaidBanks(model: model)
                            }
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                                .frame(width: 46, height: 44)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }
                        .disabled(backendSync.isPlaidBusy)
                    }
                }

                Text("Opens in Safari so bank apps like Chase return cleanly to Plaid.")
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textMuted)

                if backendSync.awaitingExternalPlaidLink {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "safari")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.cyan)
                            Text("Finish signing in to your bank in Safari, then tap Return to Duet.")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack(spacing: 8) {
                            Button {
                                Task {
                                    await backendSync.refreshAfterExternalPlaidLink(model: model, userTriggered: true)
                                }
                            } label: {
                                Text("Check Connection")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(DuetTheme.canvas)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(Color.white))
                            }
                            .disabled(backendSync.isPlaidBusy)

                            if let url = backendSync.lastPlaidLaunchURL {
                                Button {
                                    #if canImport(UIKit)
                                    UIPasteboard.general.string = url.absoluteString
                                    #endif
                                    model.showToast("Copied link — open on Mac or Safari")
                                    DuetHaptics.tap()
                                } label: {
                                    Label("Copy Link", systemImage: "doc.on.doc")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(DuetTheme.textPrimary)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 7)
                                        .background(Capsule().fill(DuetTheme.surfaceElevated))
                                }
                            }

                            Spacer()

                            Button("Dismiss") {
                                backendSync.cancelPendingPlaidLink()
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DuetTheme.textMuted)
                        }
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(DuetTheme.surfaceElevated.opacity(0.7))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75)
                    )
                }

                if let err = backendSync.lastPlaidError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !backendSync.plaidItems.isEmpty {
                    Divider().overlay(DuetTheme.separator)

                    ForEach(backendSync.plaidItems) { item in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(item.needsReauth ? DuetTheme.amber : DuetTheme.mint)
                                .frame(width: 8, height: 8)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.institutionName)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text(
                                    "\(model.profile.partner(for: item.partnerRole).name) · "
                                        + (item.needsReauth ? "Needs login refresh" : "Connected")
                                )
                                .font(.caption2)
                                .foregroundStyle(item.needsReauth ? DuetTheme.amber : DuetTheme.textSecondary)
                                if let msg = item.errorMessage, !msg.isEmpty {
                                    Text(msg)
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.amber)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }

                            Spacer()

                            Button {
                                Task {
                                    await backendSync.connectPlaidBank(
                                        for: item.partnerRole,
                                        updateItemId: item.itemId,
                                        model: model
                                    )
                                }
                            } label: {
                                Text(item.needsReauth ? "Reconnect" : "Refresh Login")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(item.needsReauth ? DuetTheme.canvas : DuetTheme.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule().fill(item.needsReauth ? DuetTheme.amber : DuetTheme.surfaceElevated)
                                    )
                            }
                            .disabled(backendSync.isPlaidBusy)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .duetCard()
    }

    // MARK: - Detected Partner Settlements

    private var settlementHintsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Detected Partner Settlements")

            ForEach(backendSync.pendingSettlementHints) { hint in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hint.merchant)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("\(model.profile.partner(for: hint.fromPartner).name) -> \(model.profile.partner(for: hint.toPartner).name) · \(hint.suggestedMethod.rawValue)")
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                        Spacer()
                        Text(model.formatCurrency(hint.amount))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(DuetTheme.mint)
                    }

                    HStack(spacing: 8) {
                        Button("Record as Settlement") {
                            backendSync.acceptSettlementHint(hint, model: model)
                            DuetHaptics.success()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DuetTheme.canvas)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.white))

                        Button("Ignore") {
                            backendSync.dismissSettlementHint(id: hint.id)
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DuetTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(DuetTheme.surfaceElevated))
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .duetCard()
    }

    // MARK: - Offline Sandbox Demo Sync

    private var sandboxDemoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Offline Demo Institutions")

            Picker("Ownership", selection: $selectedDemoOwnership) {
                Text("Joint").tag(AccountOwnership.joint)
                Text(model.profile.partnerA.name).tag(AccountOwnership.partnerA)
                Text(model.profile.partnerB.name).tag(AccountOwnership.partnerB)
            }
            .pickerStyle(.segmented)

            ForEach(Array(model.bankSyncProvider.availableInstitutions.enumerated()), id: \.element.id) { idx, inst in
                if idx > 0 {
                    Divider().overlay(DuetTheme.separator)
                }
                HStack(spacing: 12) {
                    SymbolBadge(systemName: inst.iconName, tint: Color(hex: inst.accentHex), size: 36)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(inst.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text(inst.accountPreview)
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }

                    Spacer()

                    Button {
                        Task {
                            await model.connectDemoBank(institutionId: inst.id, ownership: selectedDemoOwnership)
                            DuetHaptics.success()
                            dismiss()
                        }
                    } label: {
                        Text("Add Demo")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(DuetTheme.surfaceElevated))
                    }
                    .disabled(model.isSyncingBank)
                }
                .padding(.vertical, 3)
            }
        }
        .duetCard()
    }
}
