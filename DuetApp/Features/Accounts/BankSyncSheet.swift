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
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("🔌")
                                .font(.title2)
                            Text("Plaid-Ready Architecture")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(DuetTheme.textPrimary)
                        }
                        Text("Duet runs 100% locally with manual accounts and CSV import — no Plaid API key required. When you're ready to connect live banks, implement the `BankSyncProvider` protocol with Plaid Link SDK.")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .duetCard(glow: DuetTheme.cyan)

                    Button {
                        showCSVImport = true
                    } label: {
                        HStack(spacing: 12) {
                            Text("📥")
                                .font(.title2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Import Bank / Monarch / Mint CSV")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("Paste or import real bank statements in seconds")
                                    .font(.caption)
                                    .foregroundStyle(DuetTheme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(DuetTheme.mint)
                        }
                        .duetCard(glow: DuetTheme.mint, padding: 14)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("TRY DEMO BANK SYNC (OFFLINE SANDBOX)")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)

                        Picker("Ownership", selection: $selectedOwnership) {
                            Text("Joint").tag(AccountOwnership.joint)
                            Text(model.profile.partnerA.name).tag(AccountOwnership.partnerA)
                            Text(model.profile.partnerB.name).tag(AccountOwnership.partnerB)
                        }
                        .pickerStyle(.segmented)

                        ForEach(model.bankSyncProvider.availableInstitutions) { inst in
                            HStack(spacing: 12) {
                                Text(inst.emoji)
                                    .font(.title3)
                                    .frame(width: 40, height: 40)
                                    .background(Circle().fill(Color(hex: inst.accentHex).opacity(0.18)))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(inst.name)
                                        .font(.subheadline.weight(.bold))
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
                                    Text("Demo Sync")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(DuetTheme.canvas)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Capsule().fill(DuetTheme.mint))
                                }
                                .disabled(model.isSyncingBank)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .duetCard()
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Bank Sync & Import")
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
