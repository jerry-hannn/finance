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
                VStack(spacing: 18) {
                    VStack(spacing: 12) {
                        Text("WHO PAID WHOM?")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)

                        HStack(spacing: 12) {
                            PartnerChip(partner: model.profile.partner(for: fromPartner))
                            Button {
                                withAnimation { fromPartner = toPartner }
                                DuetHaptics.tap()
                            } label: {
                                Image(systemName: "arrow.left.arrow.right.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(DuetTheme.mint)
                            }
                            PartnerChip(partner: model.profile.partner(for: toPartner))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .duetCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("AMOUNT")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)

                        HStack {
                            Text("$")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(DuetTheme.mint)
                            TextField("0.00", text: $amountText)
                                .font(.system(size: 36, weight: .black, design: .rounded))
                                .keyboardType(.decimalPad)
                                .foregroundStyle(DuetTheme.textPrimary)
                        }

                        if !model.balanceSummary.isAllSquare {
                            HStack(spacing: 8) {
                                Button("Full Tab (\(model.formatCurrency(model.balanceSummary.amountOwed)))") {
                                    amountText = "\(model.balanceSummary.amountOwed)"
                                    if let debtor = model.balanceSummary.debtor {
                                        fromPartner = debtor
                                    }
                                    DuetHaptics.tap()
                                }
                                .font(.caption.weight(.bold))
                                .foregroundStyle(DuetTheme.canvas)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(DuetTheme.mint))

                                Button("Half") {
                                    let half = CurrencyFormatter.roundCents(model.balanceSummary.amountOwed / 2)
                                    amountText = "\(half)"
                                    DuetHaptics.tap()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(DuetTheme.surfaceElevated))
                            }
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("PAYMENT METHOD")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 8)], spacing: 8) {
                            ForEach(SettlementMethod.allCases) { rail in
                                let selected = (method == rail)
                                Button {
                                    method = rail
                                    DuetHaptics.tap()
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(rail.emoji)
                                        Text(rail.rawValue)
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(selected ? DuetTheme.mint : DuetTheme.surfaceElevated))
                                }
                            }
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("NOTE (OPTIONAL)")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)
                        TextField("e.g. Monthly groceries & rent settle-up ✨", text: $note)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.surfaceElevated))
                    }
                    .duetCard()

                    Button {
                        saveSettlement()
                    } label: {
                        Text("Record Settlement 💸")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 16).fill(DuetTheme.mint))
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
