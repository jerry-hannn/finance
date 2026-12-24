import SwiftUI
import DuetCore

/// Fast personal expenditure logger: capture amount, merchant, and category in seconds,
/// then drop into the Swipe-to-Sort queue (or optionally customize split inline).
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

    /// Collapsed by default so logging is instant and goes straight into the Swipe-to-Sort deck.
    @State private var setSplitNow: Bool = false
    @State private var splitMode: SplitMode = .personal
    @State private var customPartnerAPct: Double = 50
    @State private var exactAText: String = ""
    @State private var exactBText: String = ""
    @State private var receiptItems: [ReceiptLineItem] = []
    @State private var receiptTax: Decimal = 0
    @State private var receiptTip: Decimal = 0
    @State private var showReceiptBuilder = false

    @State private var notes: String = ""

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
        guard kind == .expense, setSplitNow else {
            return .personal
        }
        return SplitConfiguration(
            mode: splitMode,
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
                VStack(spacing: 14) {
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

                    // Fast numeric & merchant input
                    VStack(spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("$")
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(kind == .income ? DuetTheme.mint : DuetTheme.textSecondary)
                            TextField("0.00", text: $amountText)
                                .font(.system(size: 46, weight: .bold))
                                .monospacedDigit()
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(DuetTheme.textPrimary)
                        }

                        TextField(kind == .income ? "Source (e.g. Payroll)" : "Merchant (e.g. Trader Joe's)", text: $merchant)
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 12)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                    }
                    .duetCard()

                    // Category picker
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Category")

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(availableCategories) { cat in
                                    let selected = cat.id == selectedCategoryId
                                    Button {
                                        selectedCategoryId = cat.id
                                        DuetHaptics.tap()
                                    } label: {
                                        VStack(spacing: 6) {
                                            CategoryBadge(category: cat, size: 42)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 42 * 0.30, style: .continuous)
                                                        .strokeBorder(selected ? Color.white : .clear, lineWidth: 2)
                                                )
                                            Text(cat.name)
                                                .font(.caption2.weight(selected ? .semibold : .regular))
                                                .foregroundStyle(selected ? DuetTheme.textPrimary : DuetTheme.textSecondary)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 70)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .duetCard()

                    // Paid By, Account, Date, Optional Note
                    VStack(spacing: 12) {
                        HStack {
                            Text(kind == .income ? "Received By" : "Paid By")
                                .font(.subheadline)
                                .foregroundStyle(DuetTheme.textSecondary)
                            Spacer()
                            HStack(spacing: 8) {
                                partnerSelectButton(.partnerA)
                                partnerSelectButton(.partnerB)
                            }
                        }

                        Divider().overlay(DuetTheme.separator)

                        HStack {
                            Text("Account")
                                .font(.subheadline)
                                .foregroundStyle(DuetTheme.textSecondary)
                            Spacer()
                            Picker("Account", selection: $selectedAccountId) {
                                ForEach(model.data.accounts) { acct in
                                    Text(acct.name).tag(acct.id)
                                }
                            }
                            .tint(DuetTheme.textPrimary)
                        }

                        Divider().overlay(DuetTheme.separator)

                        DatePicker("Date", selection: $date, displayedComponents: .date)
                            .font(.subheadline)
                            .foregroundStyle(DuetTheme.textSecondary)
                            .tint(Color.white)

                        Divider().overlay(DuetTheme.separator)

                        TextField("Note (optional)", text: $notes)
                            .font(.subheadline)
                            .foregroundStyle(DuetTheme.textPrimary)
                    }
                    .duetCard()

                    // Optional split override (collapsed by default so logging goes straight to Swipe-to-Sort)
                    if kind == .expense {
                        optionalSplitSection
                    }

                    Button {
                        saveTransaction()
                    } label: {
                        Text(primaryButtonTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                    }
                    .disabled(parsedAmount <= 0 || merchant.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Log \(kind.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                paidBy = model.profile.activeUserRole
                if let firstAcct = model.data.accounts.first {
                    selectedAccountId = firstAcct.id
                }
                if let initial = initialSplitMode {
                    setSplitNow = true
                    splitMode = initial
                    if initial == .itemizedReceipt {
                        showReceiptBuilder = true
                    }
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
                        setSplitNow = true
                        splitMode = .itemizedReceipt
                    }
                )
            }
        }
    }

    private var primaryButtonTitle: String {
        if kind != .expense {
            return "Save \(kind.displayName)"
        }
        return setSplitNow ? "Save & Split Now" : "Log Expense"
    }

    private func partnerSelectButton(_ role: PartnerRole) -> some View {
        let p = model.profile.partner(for: role)
        let selected = paidBy == role
        return Button {
            paidBy = role
            DuetHaptics.tap()
        } label: {
            HStack(spacing: 6) {
                PartnerAvatar(partner: p, size: 18)
                Text(p.name)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textSecondary)
            .padding(.leading, 5)
            .padding(.trailing, 11)
            .padding(.vertical, 5)
            .background(Capsule().fill(selected ? Color.white : DuetTheme.surfaceElevated))
        }
    }

    private var optionalSplitSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(setSplitNow ? "Split now" : "Sort later with swipe")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text(setSplitNow
                         ? "Expense will be marked sorted immediately"
                         : "Goes to your Swipe deck (left: partner · up: 50/50 · right: myself)")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                Spacer()
                Toggle("", isOn: $setSplitNow.animation(.easeInOut(duration: 0.2)))
                    .labelsHidden()
                    .tint(DuetTheme.mint)
            }

            if setSplitNow {
                Divider().overlay(DuetTheme.separator)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                    ForEach(SplitMode.allCases.filter { $0 != .incomeProportional }) { mode in
                        let selected = splitMode == mode
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                splitMode = mode
                            }
                            DuetHaptics.tap()
                            if mode == .itemizedReceipt {
                                showReceiptBuilder = true
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: mode.iconName)
                                    .font(.caption2)
                                Text(mode.displayName)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .padding(.horizontal, 6)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Color.white : DuetTheme.surfaceElevated))
                        }
                    }
                }

                if splitMode == .customPercentage {
                    VStack(spacing: 8) {
                        Slider(value: $customPartnerAPct, in: 0...100, step: 5)
                            .tint(Color.white)
                        HStack {
                            Text("\(model.profile.partnerA.name) \(Int(customPartnerAPct))%")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(DuetTheme.textSecondary)
                            Spacer()
                            Text("\(model.profile.partnerB.name) \(100 - Int(customPartnerAPct))%")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(DuetTheme.textSecondary)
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
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(model.profile.partnerB.name) ($)")
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textSecondary)
                            TextField("0.00", text: $exactBText)
                                .keyboardType(.decimalPad)
                                .padding(9)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }
                    }
                } else if splitMode == .itemizedReceipt {
                    Button {
                        showReceiptBuilder = true
                    } label: {
                        HStack {
                            Image(systemName: "list.bullet.rectangle")
                                .font(.caption)
                            Text(receiptItems.isEmpty
                                 ? "Build itemized receipt"
                                 : "\(receiptItems.count) items · Tax \(model.formatCurrency(receiptTax)) · Tip \(model.formatCurrency(receiptTip))")
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text("Edit")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(DuetTheme.textPrimary)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                    }
                }

                if parsedAmount > 0 {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(model.profile.partnerA.name)'s share")
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textMuted)
                            Text(model.formatCurrency(liveComputedSplit.partnerAShare))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color(hex: model.profile.partnerA.accentHex))
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(model.profile.partnerB.name)'s share")
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textMuted)
                            Text(model.formatCurrency(liveComputedSplit.partnerBShare))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color(hex: model.profile.partnerB.accentHex))
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                }
            }
        }
        .duetCard()
    }

    private func saveTransaction() {
        let trimmedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedMerchant.isEmpty, parsedAmount > 0 else { return }

        // Expenses logged quickly without "Split now" enter the Swipe-to-Sort deck (isReviewed = false).
        let isImmediatelyReviewed = (kind != .expense) || setSplitNow

        let tx = DuetCore.Transaction(
            date: date,
            merchant: trimmedMerchant,
            amount: parsedAmount,
            kind: kind,
            categoryId: selectedCategoryId,
            accountId: selectedAccountId,
            paidBy: paidBy,
            split: draftSplitConfig,
            isReviewed: isImmediatelyReviewed,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        model.addTransaction(tx, applyRules: false)
        DuetHaptics.success()
        dismiss()
    }
}
