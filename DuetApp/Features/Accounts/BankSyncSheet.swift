import SwiftUI
import DuetCore

/// Plaid-ready connection flow allowing offline sandbox sync testing and direct CSV import while keeping manual entry first-class.
struct BankSyncSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var selectedOwnership: AccountOwnership = .joint
    @State private var showCSVImport = false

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
                        Text("Duet works completely offline with manual accounts and CSV statements. To connect live banks later, implement the BankSyncProvider protocol with Plaid Link.")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .duetCard()

                    Button {
                        showCSVImport = true
                    } label: {
                        HStack(spacing: 12) {
                            SymbolBadge(systemName: "square.and.arrow.down", tint: DuetTheme.mint, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Import Bank or Monarch CSV")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("Paste statements directly into your ledger")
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
        }
    }
}
