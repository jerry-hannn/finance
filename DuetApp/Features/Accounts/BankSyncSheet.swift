import SwiftUI
import DuetCore

/// Plaid-ready connection flow allowing offline sandbox sync testing and direct CSV import while keeping manual entry first-class.
struct BankSyncSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var selectedOwnership: AccountOwnership = .joint
    @State private var showCSVImport = false
    @State private var showApplePaySetup = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "lock.shield")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("Local-First & Plaid-Ready")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                        }
                        Text("Capture daily card spend automatically via Apple Pay Shortcuts, import Fidelity CMA / card CSVs (with SPAXX & autopay cleaning), or connect live Plaid in Phase 2.")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .duetCard()

                    Button {
                        showApplePaySetup = true
                    } label: {
                        HStack(spacing: 12) {
                            SymbolBadge(systemName: "wave.3.right", tint: DuetTheme.mint, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Apple Pay Auto-Capture")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("Log taps automatically into Swipe-to-Sort")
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

                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Sandbox Demo Sync")

                        Picker("Ownership", selection: $selectedOwnership) {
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
                                        await model.connectDemoBank(institutionId: inst.id, ownership: selectedOwnership)
                                        DuetHaptics.success()
                                        dismiss()
                                    }
                                } label: {
                                    Text("Sync")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(DuetTheme.canvas)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(Color.white))
                                }
                                .disabled(model.isSyncingBank)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    .duetCard()
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Import & Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showCSVImport) {
                CSVImportExportView()
                    .environment(model)
            }
            .sheet(isPresented: $showApplePaySetup) {
                ApplePaySetupView()
                    .environment(model)
            }
        }
    }
}
