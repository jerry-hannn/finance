import SwiftUI
import DuetCore

/// Line-by-line receipt splitter for groceries, Target, Costco, and dinners
/// with automatic proportional tax & tip proration.
struct ItemizedReceiptSheet: View {
    @Environment(\.dismiss) private var dismiss
    let profile: CoupleProfile
    @Binding var lineItems: [ReceiptLineItem]
    @Binding var tax: Decimal
    @Binding var tip: Decimal
    let onApplyTotal: (Decimal) -> Void

    @State private var newItemName = ""
    @State private var newItemAmountText = ""
    @State private var newItemAssignment: ItemAssignment = .sharedEven
    @State private var taxText = ""
    @State private var tipText = ""

    private var subtotal: Decimal {
        lineItems.reduce(Decimal(0)) { $0 + $1.amount }
    }

    private var grandTotal: Decimal {
        SplitEngine.receiptTotal(lineItems: lineItems, tax: tax, tip: tip)
    }

    private var previewSplit: ComputedSplit {
        let dummy = DuetCore.Transaction(
            merchant: "Receipt",
            amount: grandTotal,
            kind: .expense,
            categoryId: DefaultCategories.groceriesId,
            accountId: UUID(),
            paidBy: .partnerA,
            split: SplitConfiguration(
                mode: .itemizedReceipt,
                lineItems: lineItems,
                receiptTax: tax,
                receiptTip: tip
            )
        )
        return SplitEngine.computeSplit(for: dummy, profile: profile)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    liveBreakdownCard

                    addItemCard

                    if !lineItems.isEmpty {
                        itemsListCard
                    }

                    taxAndTipCard
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Itemize Receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApplyTotal(grandTotal)
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.white)
                    .disabled(lineItems.isEmpty)
                }
            }
            .onAppear {
                taxText = tax > 0 ? "\(tax)" : ""
                tipText = tip > 0 ? "\(tip)" : ""
            }
        }
    }

    private var liveBreakdownCard: some View {
        VStack(spacing: 12) {
            HStack {
                SectionLabel("Receipt Total")
                Spacer()
                Text(CurrencyFormatter.format(grandTotal, currencyCode: profile.currencyCode))
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(DuetTheme.textPrimary)
            }

            Divider().overlay(DuetTheme.separator)

            HStack(spacing: 10) {
                partnerPreviewBox(
                    partner: profile.partnerA,
                    totalShare: previewSplit.partnerAShare,
                    taxShare: previewSplit.taxPartnerA,
                    tipShare: previewSplit.tipPartnerA
                )
                partnerPreviewBox(
                    partner: profile.partnerB,
                    totalShare: previewSplit.partnerBShare,
                    taxShare: previewSplit.taxPartnerB,
                    tipShare: previewSplit.tipPartnerB
                )
            }
        }
        .duetCard()
    }

    private func partnerPreviewBox(partner: Partner, totalShare: Decimal, taxShare: Decimal, tipShare: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                PartnerAvatar(partner: partner, size: 18)
                Text(partner.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DuetTheme.textSecondary)
            }
            Text(CurrencyFormatter.format(totalShare, currencyCode: profile.currencyCode))
                .font(.headline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(DuetTheme.textPrimary)
            if taxShare > 0 || tipShare > 0 {
                Text("incl. \(CurrencyFormatter.format(taxShare + tipShare, currencyCode: profile.currencyCode)) tax & tip")
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DuetTheme.surfaceElevated))
    }

    private var addItemCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Add Line Item")

            HStack(spacing: 8) {
                TextField("Item description", text: $newItemName)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))

                TextField("$0.00", text: $newItemAmountText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.plain)
                    .frame(width: 88)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
            }

            HStack(spacing: 6) {
                ForEach(ItemAssignment.allCases.filter { $0 != .sharedFair }) { option in
                    let selected = newItemAssignment == option
                    Button {
                        newItemAssignment = option
                        DuetHaptics.tap()
                    } label: {
                        Text(option.displayName(for: profile))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(selected ? Color.white : DuetTheme.surfaceElevated))
                    }
                }

                Spacer()

                Button {
                    addItem()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.white)
                }
            }
        }
        .duetCard()
    }

    private var itemsListCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Items (\(lineItems.count))")

            ForEach($lineItems) { $item in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Menu {
                            ForEach(ItemAssignment.allCases.filter { $0 != .sharedFair }) { opt in
                                Button(opt.displayName(for: profile)) {
                                    item.assignment = opt
                                }
                            }
                        } label: {
                            Text(item.assignment.displayName(for: profile))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(DuetTheme.cyan)
                        }
                    }
                    Spacer()
                    Text(CurrencyFormatter.format(item.amount, currencyCode: profile.currencyCode))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                    Button {
                        lineItems.removeAll { $0.id == item.id }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .duetCard()
    }

    private var taxAndTipCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Tax & Tip (Prorated by Subtotal)")

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tax ($)")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                    TextField("0.00", text: $taxText)
                        .keyboardType(.decimalPad)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                        .onChange(of: taxText) { _, val in
                            tax = Decimal(string: val) ?? 0
                        }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Tip ($)")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                    TextField("0.00", text: $tipText)
                        .keyboardType(.decimalPad)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                        .onChange(of: tipText) { _, val in
                            tip = Decimal(string: val) ?? 0
                        }
                }
            }

            HStack(spacing: 8) {
                Text("Tip preset")
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textMuted)
                ForEach([15, 18, 20, 22], id: \.self) { pct in
                    Button("\(pct)%") {
                        let computed = CurrencyFormatter.roundCents(subtotal * Decimal(pct) / 100)
                        tip = computed
                        tipText = "\(computed)"
                        DuetHaptics.tap()
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DuetTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(DuetTheme.surfaceElevated))
                }
            }
        }
        .duetCard()
    }

    private func addItem() {
        let trimmed = newItemName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let dec = Decimal(string: newItemAmountText), dec > 0 else { return }
        lineItems.append(ReceiptLineItem(name: trimmed, amount: dec, assignment: newItemAssignment))
        newItemName = ""
        newItemAmountText = ""
        DuetHaptics.tap()
    }
}
