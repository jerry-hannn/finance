import SwiftUI
import DuetCore
#if canImport(UIKit)
import UIKit
#endif

/// Records a full or partial settle-up transfer between partners, with direct Venmo & Apple Cash deep links.
struct SettleUpSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var fromPartner: PartnerRole = .partnerB
    @State private var amountText: String = ""
    @State private var method: SettlementMethod = .venmo
    @State private var note: String = ""

    private var toPartner: PartnerRole {
        model.profile.otherRole(from: fromPartner)
    }

    private var parsedAmount: Decimal {
        Decimal(string: amountText.replacingOccurrences(of: ",", with: "")) ?? 0
    }

    private var recipientPartner: Partner {
        model.profile.partner(for: toPartner)
    }

    private var paymentNote: String {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Duet settle-up" : trimmed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 12) {
                        SectionLabel("Direction")

                        HStack(spacing: 12) {
                            PartnerChip(partner: model.profile.partner(for: fromPartner))
                            Button {
                                withAnimation { fromPartner = toPartner }
                                DuetHaptics.tap()
                            } label: {
                                Image(systemName: "arrow.left.arrow.right")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(DuetTheme.surfaceElevated))
                            }
                            PartnerChip(partner: recipientPartner)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .duetCard()

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Amount")

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("$")
                                .font(.system(size: 30, weight: .semibold))
                                .foregroundStyle(DuetTheme.textSecondary)
                            TextField("0.00", text: $amountText)
                                .font(.system(size: 36, weight: .bold))
                                .keyboardType(.decimalPad)
                                .monospacedDigit()
                                .foregroundStyle(DuetTheme.textPrimary)
                        }

                        if !model.balanceSummary.isAllSquare {
                            HStack(spacing: 8) {
                                Button("Full Balance (\(model.formatCurrency(model.balanceSummary.amountOwed)))") {
                                    amountText = "\(model.balanceSummary.amountOwed)"
                                    if let debtor = model.balanceSummary.debtor {
                                        fromPartner = debtor
                                    }
                                    DuetHaptics.tap()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.canvas)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Color.white))

                                Button("Half") {
                                    let half = CurrencyFormatter.roundCents(model.balanceSummary.amountOwed / 2)
                                    amountText = "\(half)"
                                    DuetHaptics.tap()
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(DuetTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(DuetTheme.surfaceElevated))
                            }
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Payment Method")

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                            ForEach(SettlementMethod.allCases) { rail in
                                let selected = (method == rail)
                                Button {
                                    method = rail
                                    DuetHaptics.tap()
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: rail.iconName)
                                            .font(.caption)
                                        Text(rail.rawValue)
                                            .font(.caption.weight(.medium))
                                    }
                                    .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Color.white : DuetTheme.surfaceElevated))
                                }
                            }
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Note (Optional)")
                        TextField("Monthly groceries & rent", text: $note)
                            .padding(11)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                    }
                    .duetCard()

                    // Direct payment deep links (Venmo / Apple Cash via Messages)
                    if parsedAmount > 0 {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel("Send Payment Directly")

                            HStack(spacing: 10) {
                                Button {
                                    openVenmo(action: .pay)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.up.right.circle")
                                            .font(.caption.weight(.semibold))
                                        Text(recipientHandleLabel(prefix: "Pay on Venmo"))
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(DuetTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                                }

                                Button {
                                    openMessagesForAppleCash()
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "apple.logo")
                                            .font(.caption)
                                        Text("Apple Cash")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(DuetTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                                }
                            }

                            if PaymentLinkBuilder.sanitizedVenmoHandle(recipientPartner.venmoHandle) == nil {
                                Text("Add \(recipientPartner.name)'s Venmo handle in Settings to pre-fill the recipient.")
                                    .font(.caption2)
                                    .foregroundStyle(DuetTheme.textMuted)
                            }
                        }
                        .duetCard()
                    }

                    Button {
                        saveSettlement()
                    } label: {
                        Text("Record Settlement")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                    }
                    .disabled(parsedAmount <= 0)
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Settle Up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                if let debtor = model.balanceSummary.debtor {
                    fromPartner = debtor
                    amountText = "\(model.balanceSummary.amountOwed)"
                }
            }
        }
    }

    private func recipientHandleLabel(prefix: String) -> String {
        if let handle = PaymentLinkBuilder.sanitizedVenmoHandle(recipientPartner.venmoHandle) {
            return "Venmo @\(handle)"
        }
        return prefix
    }

    private func openVenmo(action: PaymentLinkBuilder.VenmoAction) {
        method = .venmo
        guard let url = PaymentLinkBuilder.venmoURL(
            action: action,
            recipientHandle: recipientPartner.venmoHandle,
            amount: parsedAmount,
            note: paymentNote
        ) else { return }

        DuetHaptics.medium()
        #if canImport(UIKit)
        if UIApplication.shared.canOpenURL(url) {
            openURL(url)
        } else if let fallback = PaymentLinkBuilder.venmoWebFallbackURL(recipientHandle: recipientPartner.venmoHandle) {
            openURL(fallback)
        }
        #else
        openURL(url)
        #endif
    }

    private func openMessagesForAppleCash() {
        method = .appleCash
        let formatted = model.formatCurrency(parsedAmount)
        let msg = "Sending \(formatted) via Apple Cash for \(paymentNote)."
        guard let url = PaymentLinkBuilder.messagesURL(body: msg) else { return }
        DuetHaptics.medium()
        openURL(url)
    }

    private func saveSettlement() {
        guard parsedAmount > 0 else { return }
        let settlement = Settlement(
            date: Date(),
            fromPartner: fromPartner,
            toPartner: toPartner,
            amount: parsedAmount,
            method: method,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        model.recordSettlement(settlement)
        DuetHaptics.success()
        dismiss()
    }
}
