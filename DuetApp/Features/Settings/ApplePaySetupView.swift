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
                                Text("Automatic Apple Pay Capture")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("No bank login or Plaid quota needed")
                                    .font(.caption)
                                    .foregroundStyle(DuetTheme.textSecondary)
                            }
                        }

                        Text("Connect iOS Shortcuts once on each iPhone. Every time either of you taps Apple Pay with Bilt, Chase, Amex, Capital One, or BoA, Duet silently captures the charge into your Swipe-to-Sort deck.")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("60-Second Setup (iOS Shortcuts)")

                        stepRow(number: 1, title: "Open Shortcuts -> Automation", detail: "Tap + to create a new Personal Automation and choose Wallet (or Transaction on iOS 17).")
                        Divider().overlay(DuetTheme.separator)
                        stepRow(number: 2, title: "Select Your Credit Cards", detail: "Pick your Chase, Bilt, Amex, Capital One, or BoA cards. Set to Run Immediately so it logs silently.")
                        Divider().overlay(DuetTheme.separator)
                        stepRow(number: 3, title: "Add 'Log Expense to Duet'", detail: "Tap Create New Shortcut, search for Duet, and select Log Expense to Duet.")
                        Divider().overlay(DuetTheme.separator)
                        stepRow(number: 4, title: "Map Shortcut Input Fields", detail: "Link Amount -> Shortcut Input (Amount), Merchant -> Shortcut Input (Merchant), and Card -> Shortcut Input (Card or Pass).")
                    }
                    .duetCard()

                    // Interactive Simulator Tester
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Test Capture Pipeline")
                        Text("Simulate an incoming Apple Pay tap to verify card matching, category inference, and Swipe-to-Sort intake.")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)

                        HStack(spacing: 8) {
                            TextField("Merchant", text: $sampleMerchant)
                                .font(.subheadline)
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))

                            TextField("Amount", text: $sampleAmount)
                                .font(.subheadline)
                                .keyboardType(.decimalPad)
                                .frame(width: 90)
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }

                        TextField("Wallet Card Name (e.g. Sapphire Preferred, Bilt, Amex Gold)", text: $sampleCard)
                            .font(.caption)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))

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
