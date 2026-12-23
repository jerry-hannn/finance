import SwiftUI
import DuetCore
#if canImport(UIKit)
import UIKit
#endif

/// Paste-and-preview CSV importer (for Chase/Amex/Monarch/Mint statements) + one-tap CSV exporter.
struct CSVImportExportView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var csvInput = """
    Date,Merchant,Amount,Type,Category,Split,Notes
    2026-12-18,Trader Joe's,-84.20,Expense,Groceries,50/50,Sunday restock
    2026-12-19,Blue Bottle Coffee,-13.50,Expense,Coffee,Treat,Morning lattes
    """
    @State private var selectedAccountId = UUID()
    @State private var paidBy: PartnerRole = .partnerA
    @State private var defaultSplit: SplitMode = .even
    @State private var parsedRows: [CSVParsedRow] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("IMPORT CSV STATEMENT")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)

                        Text("Paste CSV rows from your bank, Monarch, or Mint. Supports Date, Merchant, Amount, Type, Category, Split, and Notes columns.")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)

                        TextEditor(text: $csvInput)
                            .font(.system(.caption, design: .monospaced))
                            .frame(height: 120)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.surfaceElevated))

                        HStack {
                            Picker("Account", selection: $selectedAccountId) {
                                ForEach(model.data.accounts) { acct in
                                    Text(acct.name).tag(acct.id)
                                }
                            }
                            .tint(DuetTheme.mint)

                            Spacer()

                            Picker("Paid By", selection: $paidBy) {
                                Text(model.profile.partnerA.name).tag(PartnerRole.partnerA)
                                Text(model.profile.partnerB.name).tag(PartnerRole.partnerB)
                            }
                            .tint(DuetTheme.cyan)
                        }

                        HStack(spacing: 10) {
                            Button("Preview Rows") {
                                parsedRows = CSVService.parseTransactions(from: csvInput)
                                DuetHaptics.tap()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.surfaceElevated))

                            Button("Import (\(parsedRows.count))") {
                                _ = model.importCSVRows(
                                    parsedRows,
                                    accountId: selectedAccountId,
                                    paidBy: paidBy,
                                    defaultSplitMode: defaultSplit
                                )
                                DuetHaptics.success()
                                dismiss()
                            }
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.mint))
                            .disabled(parsedRows.isEmpty)
                        }
                    }
                    .duetCard()

                    if !parsedRows.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("PREVIEW (\(parsedRows.count) PARSED)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(DuetTheme.textMuted)

                            ForEach(parsedRows.prefix(8)) { row in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(row.merchant)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(DuetTheme.textPrimary)
                                        Text("\(row.date.formatted(date: .abbreviated, time: .omitted)) • \(row.rawCategory ?? "Auto")")
                                            .font(.caption2)
                                            .foregroundStyle(DuetTheme.textSecondary)
                                    }
                                    Spacer()
                                    Text(model.formatCurrency(row.amount))
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(row.kind == .income ? DuetTheme.mint : DuetTheme.textPrimary)
                                }
                            }
                        }
                        .duetCard()
                    }

                    // Export section
                    VStack(alignment: .leading, spacing: 10) {
                        Text("EXPORT ALL DATA TO CSV")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)
                        Text("Includes partner shares, split modes, categories, and review status for \(model.data.transactions.count) transactions.")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)

                        Button {
                            let exported = model.exportCSV()
                            #if canImport(UIKit)
                            UIPasteboard.general.string = exported
                            #endif
                            DuetHaptics.success()
                            model.showToast("Copied full CSV to clipboard 📋")
                        } label: {
                            Label("Copy Full CSV Export", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 13).fill(DuetTheme.cyan))
                        }
                    }
                    .duetCard()
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("CSV Import & Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            .onAppear {
                if let first = model.data.accounts.first { selectedAccountId = first.id }
                parsedRows = CSVService.parseTransactions(from: csvInput)
            }
        }
    }
}
