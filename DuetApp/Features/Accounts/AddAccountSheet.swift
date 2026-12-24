import SwiftUI
import DuetCore

/// Matte-obsidian manual account creation sheet with explicit labels for checking, HYSA, credit cards, brokerage, and loans.
struct AddAccountSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var institution = ""
    @State private var type: AccountType = .creditCard
    @State private var ownership: AccountOwnership = .partnerA
    @State private var balanceText = ""
    @State private var creditLimitText = ""
    @State private var aprText = ""
    @State private var mask = ""

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && Decimal(string: balanceText.replacingOccurrences(of: ",", with: "")) != nil
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Account Details")

                        DuetLabeledField(
                            label: "Account Name",
                            placeholder: "e.g. Sapphire Preferred, Fidelity CMA",
                            text: $name
                        )

                        DuetLabeledField(
                            label: "Institution",
                            placeholder: "e.g. Chase, Amex, Bilt, Fidelity",
                            text: $institution
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("ACCOUNT TYPE")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)

                            HStack {
                                Image(systemName: type.iconName)
                                    .font(.subheadline)
                                    .foregroundStyle(DuetTheme.textSecondary)
                                Picker("Type", selection: $type) {
                                    ForEach(AccountType.allCases) { t in
                                        Text(t.displayName).tag(t)
                                    }
                                }
                                .tint(DuetTheme.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("OWNER")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            Picker("Owner", selection: $ownership) {
                                Text(model.profile.partnerA.name).tag(AccountOwnership.partnerA)
                                Text(model.profile.partnerB.name).tag(AccountOwnership.partnerB)
                                Text("Joint").tag(AccountOwnership.joint)
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel(type.isLiability ? "Balance & Credit Terms" : "Balance & Details")

                        DuetCurrencyField(
                            label: type.isLiability ? "Current Balance Owed" : "Current Balance",
                            placeholder: "0.00",
                            text: $balanceText
                        )

                        if type == .creditCard {
                            DuetCurrencyField(
                                label: "Credit Limit (Optional)",
                                placeholder: "15000",
                                text: $creditLimitText,
                                helper: "Used to compute household credit utilization in Wealth."
                            )
                        }

                        if type == .creditCard || type == .savings || type == .loan {
                            DuetCurrencyField(
                                label: type == .savings ? "APY (Optional)" : "APR (Optional)",
                                prefix: "",
                                suffix: "%",
                                placeholder: type == .savings ? "4.30" : "21.99",
                                text: $aprText
                            )
                        }

                        DuetLabeledField(
                            label: "Last 4 Digits (Optional)",
                            placeholder: "4821",
                            text: $mask,
                            keyboard: .numberPad
                        )
                    }
                    .duetCard()

                    Button {
                        saveAccount()
                    } label: {
                        Text("Add Account")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(canSave ? Color.white : Color.white.opacity(0.3))
                            )
                    }
                    .disabled(!canSave)
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Add Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear {
                ownership = model.profile.activeUserRole == .partnerB ? .partnerB : .partnerA
            }
        }
    }

    private func saveAccount() {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              let bal = Decimal(string: balanceText.replacingOccurrences(of: ",", with: "")) else { return }
        let cleanMask = mask.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = Account(
            name: cleanName,
            institution: institution.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Manual"
                : institution.trimmingCharacters(in: .whitespacesAndNewlines),
            type: type,
            ownership: ownership,
            balance: abs(bal),
            creditLimit: Decimal(string: creditLimitText.replacingOccurrences(of: ",", with: "")),
            apr: Double(aprText),
            mask: cleanMask.isEmpty ? nil : String(cleanMask.suffix(4)),
            isManual: true
        )
        model.addAccount(account)
        DuetHaptics.success()
        dismiss()
    }
}
