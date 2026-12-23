import SwiftUI
import DuetCore

/// Records a full or partial settle-up transfer between partners without distorting monthly spending.
struct SettleUpSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var fromPartner: PartnerRole = .partnerB
    @State private var amountText: String = ""
    @State private var method: SettlementMethod = .venmo
    @State private var note: String = ""

    private var toPartner: PartnerRole {
        model.profile.otherRole(from: fromPartner)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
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
                            PartnerChip(partner: model.profile.partner(for: toPartner))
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
                    .disabled((Decimal(string: amountText) ?? 0) <= 0)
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

    private func saveSettlement() {
        guard let amount = Decimal(string: amountText), amount > 0 else { return }
        let settlement = Settlement(
            date: Date(),
            fromPartner: fromPartner,
            toPartner: toPartner,
            amount: amount,
            method: method,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        model.recordSettlement(settlement)
        DuetHaptics.success()
        dismiss()
    }
}
