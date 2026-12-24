import SwiftUI
import DuetCore

/// Step-by-step setup guide for capturing every Apple Pay tap automatically into Duet's Swipe-to-Sort deck,
/// plus an interactive test tap simulator.
struct ApplePaySetupView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var sampleMerchant = "Trader Joe's"
    @State private var sampleAmount = "42.80"
    @State private var sampleCard = "Sapphire Preferred"
    @State private var lastResultNote: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            SymbolBadge(systemName: "wave.3.right", tint: DuetTheme.mint, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Apple Pay Capture")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("Optional iOS Shortcuts automation")
                                    .font(.caption)
                                    .foregroundStyle(DuetTheme.textSecondary)
                            }
                        }

                        Text("Log Apple Pay purchases automatically into your Swipe-to-Sort queue using a personal Shortcuts automation.")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Shortcuts Setup")

                        stepRow(number: 1, title: "Open Shortcuts -> Automation", detail: "Tap + to create a Personal Automation and choose Wallet (or Transaction).")
                        Divider().overlay(DuetTheme.separator)
                        stepRow(number: 2, title: "Select Your Cards", detail: "Choose the cards you want to track and set to Run Immediately.")
                        Divider().overlay(DuetTheme.separator)
                        stepRow(number: 3, title: "Add 'Log Expense to Duet'", detail: "Search for Duet and select Log Expense to Duet.")
                        Divider().overlay(DuetTheme.separator)
                        stepRow(number: 4, title: "Map Input Fields", detail: "Link Amount, Merchant, and Card from Shortcut Input.")
                    }
                    .duetCard()

                    // Interactive Simulator Tester
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Test Capture")

                        HStack(alignment: .top, spacing: 10) {
                            DuetLabeledField(label: "Merchant", placeholder: "Trader Joe's", text: $sampleMerchant)
                            DuetCurrencyField(label: "Amount", placeholder: "42.80", text: $sampleAmount)
                                .frame(width: 118)
                        }

                        DuetLabeledField(
                            label: "Wallet Card Name",
                            placeholder: "e.g. Sapphire Preferred, Bilt, Amex Gold",
                            text: $sampleCard
                        )

                        Button {
                            simulateTap()
                        } label: {
                            Text("Simulate Apple Pay Tap")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
                        }

                        if let note = lastResultNote {
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(DuetTheme.mint)
                        }
                    }
                    .duetCard()
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Apple Pay Capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func stepRow(number: Int, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(DuetTheme.canvas)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.white))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func simulateTap() {
        guard let amt = Decimal(string: sampleAmount), amt > 0, !sampleMerchant.isEmpty else { return }
        let decision = model.simulateApplePayTap(
            amount: amt,
            merchant: sampleMerchant,
            cardName: sampleCard.isEmpty ? nil : sampleCard
        )
        DuetHaptics.success()
        switch decision {
        case .accepted(let tx):
            let acctName = model.account(for: tx.accountId)?.name ?? "Default Account"
            let catName = model.category(for: tx.categoryId).name
            lastResultNote = "Captured \(model.formatCurrency(tx.amount)) at \(tx.merchant) (\(catName) · \(acctName)) into Swipe-to-Sort."
        case .mergedDuplicate:
            lastResultNote = "Deduplicated: matching charge already exists within 3 days."
        case .ignoredNoise(let reason):
            lastResultNote = "Filtered noise: \(reason)."
        }
    }
}
