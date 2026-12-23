import SwiftUI
import DuetCore

/// Manual account creation sheet supporting checking, HYSA, credit cards, brokerage, retirement, crypto, property, and loans.
struct AddAccountSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var institution = ""
    @State private var type: AccountType = .checking
    @State private var ownership: AccountOwnership = .joint
    @State private var balanceText = ""
    @State private var creditLimitText = ""
    @State private var aprText = ""
    @State private var mask = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Account Basics") {
                    TextField("Account Name (e.g. Sapphire Preferred, Joint HYSA)", text: $name)
                    TextField("Institution (e.g. Chase, SoFi, Fidelity)", text: $institution)
                    Picker("Type", selection: $type) {
                        ForEach(AccountType.allCases) { t in
                            Text("\(t.emoji) \(t.displayName)").tag(t)
                        }
                    }
                    Picker("Owner", selection: $ownership) {
                        Text("💫 Joint (Shared)").tag(AccountOwnership.joint)
                        Text("\(model.profile.partnerA.emoji) \(model.profile.partnerA.name)").tag(AccountOwnership.partnerA)
                        Text("\(model.profile.partnerB.emoji) \(model.profile.partnerB.name)").tag(AccountOwnership.partnerB)
                    }
                }

                Section(type.isLiability ? "Current Balance Owed" : "Current Balance") {
                    HStack {
                        Text("$")
                        TextField("0.00", text: $balanceText)
                            .keyboardType(.decimalPad)
                    }

                    if type == .creditCard {
                        HStack {
                            Text("Limit $")
                            TextField("10000", text: $creditLimitText)
                                .keyboardType(.decimalPad)
                        }
                    }

                    if type == .creditCard || type == .savings || type == .loan {
                        HStack {
                            Text(type == .savings ? "APY %" : "APR %")
                            TextField(type == .savings ? "4.30" : "21.99", text: $aprText)
                                .keyboardType(.decimalPad)
                        }
                    }

                    TextField("Last 4 digits (optional)", text: $mask)
                }
            }
            .navigationTitle("Add Manual Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanName.isEmpty, let bal = Decimal(string: balanceText) else { return }
                        let account = Account(
                            name: cleanName,
                            institution: institution.isEmpty ? "Manual" : institution,
                            type: type,
                            ownership: ownership,
                            balance: abs(bal),
                            creditLimit: Decimal(string: creditLimitText),
                            apr: Double(aprText),
                            mask: mask.isEmpty ? nil : String(mask.suffix(4)),
                            isManual: true
                        )
                        model.addAccount(account)
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || Decimal(string: balanceText) == nil)
                }
            }
        }
    }
}
