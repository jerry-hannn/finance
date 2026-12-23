import SwiftUI
import DuetCore

/// Full-featured manual Expense / Income / Transfer composer with native 8-mode couple splitting
/// and built-in itemized receipt builder.
struct AddTransactionSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var initialSplitMode: SplitMode?

    @State private var kind: TransactionKind = .expense
    @State private var amountText: String = ""
    @State private var merchant: String = ""
    @State private var date: Date = Date()
    @State private var selectedCategoryId: UUID = DefaultCategories.diningId
    @State private var selectedAccountId: UUID = UUID()
    @State private var paidBy: PartnerRole = .partnerA

    @State private var splitMode: SplitMode = .even
    @State private var customPartnerAPct: Double = 50
    @State private var exactAText: String = ""
    @State private var exactBText: String = ""
    @State private var receiptItems: [ReceiptLineItem] = []
    @State private var receiptTax: Decimal = 0
    @State private var receiptTip: Decimal = 0
    @State private var showReceiptBuilder = false

    @State private var notes: String = ""
    @State private var tagsText: String = ""

    private var parsedAmount: Decimal {
        Decimal(string: amountText.replacingOccurrences(of: ",", with: "")) ?? 0
    }

    private var availableCategories: [FinanceCategory] {
        switch kind {
        case .income:
            return model.data.categories.filter(\.isIncome)
        case .transfer:
            return model.data.categories.filter { $0.group == .transfers }
        case .expense:
            return model.data.categories.filter { !$0.isIncome && $0.group != .transfers }
        }
    }

    private var draftSplitConfig: SplitConfiguration {
        SplitConfiguration(
            mode: kind == .expense ? splitMode : .personal,
            partnerAPercentage: customPartnerAPct,
            partnerAExactAmount: Decimal(string: exactAText) ?? 0,
            partnerBExactAmount: Decimal(string: exactBText) ?? 0,
            lineItems: receiptItems,
            receiptTax: receiptTax,
            receiptTip: receiptTip
        )
    }

    private var liveComputedSplit: ComputedSplit {
        let draft = DuetCore.Transaction(
            date: date,
            merchant: merchant.isEmpty ? "Expense" : merchant,
            amount: parsedAmount,
            kind: kind,
            categoryId: selectedCategoryId,
            accountId: selectedAccountId,
            paidBy: paidBy,
            split: draftSplitConfig
        )
        return SplitEngine.computeSplit(for: draft, profile: model.profile)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Type", selection: $kind) {
                        ForEach(TransactionKind.allCases) { k in
                            Text(k.displayName).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { _, newKind in
                        if newKind == .income {
                            selectedCategoryId = DefaultCategories.paycheckId
                        } else if newKind == .transfer {
                            selectedCategoryId = DefaultCategories.transferId
                        } else {
                            selectedCategoryId = DefaultCategories.diningId
                        }
                    }

                    // Giant tactile amount input
                    VStack(spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("$")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .foregroundStyle(kind == .income ? DuetTheme.mint : DuetTheme.textSecondary)
                            TextField("0.00", text: $amountText)
                                .font(.system(size: 46, weight: .black, design: .rounded))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(DuetTheme.textPrimary)
                        }

                        TextField(kind == .income ? "Paycheck or source" : "Merchant (e.g. Trader Joe's, Ramen Nagi)", text: $merchant)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.surfaceElevated))
                    }
                    .duetCard()

                    // Category emoji selector
                    VStack(alignment: .leading, spacing: 10) {
                        Text("CATEGORY")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(availableCategories) { cat in
                                    let selected = cat.id == selectedCategoryId
                                    Button {
                                        selectedCategoryId = cat.id
                                        if let defSplit = cat.defaultSplitMode, initialSplitMode == nil, kind == .expense {
                                            splitMode = defSplit
                                        }
                                        DuetHaptics.tap()
                                    } label: {
                                        VStack(spacing: 5) {
                                            CategoryBadge(category: cat, size: 42)
                                                .overlay(
                                                    Circle().strokeBorder(selected ? DuetTheme.mint : .clear, lineWidth: 2.5)
                                                )
                                            Text(cat.name)
                                                .font(.caption2.weight(selected ? .bold : .regular))
                                                .foregroundStyle(selected ? DuetTheme.textPrimary : DuetTheme.textSecondary)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 72)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .duetCard()

                    // Paid By + Account + Date
                    VStack(spacing: 12) {
                        HStack {
                            Text(kind == .income ? "Received By" : "Paid By")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textSecondary)
                            Spacer()
                            HStack(spacing: 8) {
                                partnerSelectButton(.partnerA)
                                partnerSelectButton(.partnerB)
                            }
                        }

                        Divider().overlay(DuetTheme.borderSubtle)

                        HStack {
                            Text("Account")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textSecondary)
                            Spacer()
                            Picker("Account", selection: $selectedAccountId) {
                                ForEach(model.data.accounts) { acct in
                                    Text("\(acct.type.emoji) \(acct.name)").tag(acct.id)
                                }
                            }
                            .tint(DuetTheme.mint)
                        }

                        Divider().overlay(DuetTheme.borderSubtle)

                        DatePicker("Date", selection: $date, displayedComponents: .date)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textSecondary)
                            .tint(DuetTheme.mint)
                    }
                    .duetCard()

                    // Native Better Expense Splitting Section
                    if kind == .expense {
                        splitConfiguratorCard
                    }

                    // Notes & Tags
                    VStack(alignment: .leading, spacing: 10) {
                        Text("NOTES & TAGS")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)

                        TextField("Add a vibe note or memory...", text: $notes)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(DuetTheme.surfaceElevated))

                        TextField("Tags (comma separated, e.g. date-night, japan)", text: $tagsText)
                            .font(.caption)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(DuetTheme.surfaceElevated))
                    }
                    .duetCard()

                    Button {
                        saveTransaction()
                    } label: {
                        Text("Save \(kind.displayName) ✨")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 16).fill(DuetTheme.mint))
                    }
                    .disabled(parsedAmount <= 0 || merchant.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Add \(kind.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                paidBy = model.profile.activeUserRole
                splitMode = initialSplitMode ?? model.profile.defaultSplitMode
                if let firstAcct = model.data.accounts.first {
                    selectedAccountId = firstAcct.id
                }
                if initialSplitMode == .itemizedReceipt {
                    showReceiptBuilder = true
                }
            }
            .sheet(isPresented: $showReceiptBuilder) {
                ItemizedReceiptSheet(
                    profile: model.profile,
                    lineItems: $receiptItems,
                    tax: $receiptTax,
                    tip: $receiptTip,
                    onApplyTotal: { total in
                        amountText = "\(total)"
                        splitMode = .itemizedReceipt
                    }
                )
            }
        }
    }

    private func partnerSelectButton(_ role: PartnerRole) -> some View {
        let p = model.profile.partner(for: role)
        let selected = paidBy == role
        let color = Color(hex: p.accentHex)
        return Button {
            paidBy = role
            DuetHaptics.tap()
        } label: {
            HStack(spacing: 5) {
                Text(p.emoji)
                Text(p.name).font(.caption.weight(.bold))
            }
            .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(selected ? color : DuetTheme.surfaceElevated))
        }
    }

    private var splitConfiguratorCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("HOW SHOULD WE SPLIT THIS?")
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(DuetTheme.textMuted)
                Spacer()
                SplitModeBadge(mode: splitMode)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                ForEach(SplitMode.allCases) { mode in
                    let selected = splitMode == mode
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            splitMode = mode
                        }
                        DuetHaptics.tap()
                        if mode == .itemizedReceipt {
                            showReceiptBuilder = true
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(mode.emoji).font(.caption)
                            Text(mode.displayName)
                                .font(.caption2.weight(.bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .padding(.horizontal, 6)
                        .background(RoundedRectangle(cornerRadius: 11).fill(selected ? DuetTheme.mint : DuetTheme.surfaceElevated))
                    }
                }
            }

            // Mode-specific controls
            if splitMode == .customPercentage {
                VStack(spacing: 8) {
                    Slider(value: $customPartnerAPct, in: 0...100, step: 5)
                        .tint(DuetTheme.lilac)
                    HStack {
                        Text("\(model.profile.partnerA.name): \(Int(customPartnerAPct))%")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color(hex: model.profile.partnerA.accentHex))
                        Spacer()
                        Text("\(model.profile.partnerB.name): \(100 - Int(customPartnerAPct))%")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color(hex: model.profile.partnerB.accentHex))
                    }
                }
            } else if splitMode == .exactAmounts {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(model.profile.partnerA.name) ($)")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textSecondary)
                        TextField("0.00", text: $exactAText)
                            .keyboardType(.decimalPad)
                            .padding(9)
                            .background(RoundedRectangle(cornerRadius: 10).fill(DuetTheme.surfaceElevated))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(model.profile.partnerB.name) ($)")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textSecondary)
                        TextField("0.00", text: $exactBText)
                            .keyboardType(.decimalPad)
                            .padding(9)
                            .background(RoundedRectangle(cornerRadius: 10).fill(DuetTheme.surfaceElevated))
                    }
                }
            } else if splitMode == .itemizedReceipt {
                Button {
                    showReceiptBuilder = true
                } label: {
                    HStack {
                        Text("🧾 \(receiptItems.isEmpty ? "Build Itemized Receipt" : "\(receiptItems.count) items • Tax \(model.formatCurrency(receiptTax)) • Tip \(model.formatCurrency(receiptTip))")")
                            .font(.caption.weight(.bold))
                        Spacer()
                        Text("Edit →")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(DuetTheme.amber)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.amber.opacity(0.14)))
                }
            }

            // Live transparent preview
            if parsedAmount > 0 {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(model.profile.partnerA.emoji) \(model.profile.partnerA.name)'s share")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                        Text(model.formatCurrency(liveComputedSplit.partnerAShare))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Color(hex: model.profile.partnerA.accentHex))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(model.profile.partnerB.emoji) \(model.profile.partnerB.name)'s share")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                        Text(model.formatCurrency(liveComputedSplit.partnerBShare))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Color(hex: model.profile.partnerB.accentHex))
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.surfaceElevated))
            }
        }
        .duetCard(glow: DuetTheme.lilac)
    }

    private func saveTransaction() {
        let trimmedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedMerchant.isEmpty, parsedAmount > 0 else { return }

        let tags = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let tx = DuetCore.Transaction(
            date: date,
            merchant: trimmedMerchant,
            amount: parsedAmount,
            kind: kind,
            categoryId: selectedCategoryId,
            accountId: selectedAccountId,
            paidBy: paidBy,
            split: draftSplitConfig,
            isReviewed: true,
            tags: tags,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        model.addTransaction(tx, applyRules: false)
        DuetHaptics.success()
        dismiss()
    }
}
