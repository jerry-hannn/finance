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
                VStack(spacing: 16) {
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
            .navigationTitle("Receipt Splitter 🧾")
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
                    .fontWeight(.bold)
                    .foregroundStyle(DuetTheme.mint)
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
                Text("Receipt Total")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DuetTheme.textMuted)
                Spacer()
                Text(CurrencyFormatter.format(grandTotal, currencyCode: profile.currencyCode))
                    .font(.title2.weight(.black))
                    .monospacedDigit()
                    .foregroundStyle(DuetTheme.textPrimary)
            }

            Divider().overlay(DuetTheme.borderSubtle)

            HStack(spacing: 12) {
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
        .duetCard(glow: DuetTheme.amber)
    }

    private func partnerPreviewBox(partner: Partner, totalShare: Decimal, taxShare: Decimal, tipShare: Decimal) -> some View {
        let color = Color(hex: partner.accentHex)
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(partner.emoji) \(partner.name)")
                .font(.caption.weight(.bold))
                .foregroundStyle(color)
            Text(CurrencyFormatter.format(totalShare, currencyCode: profile.currencyCode))
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(DuetTheme.textPrimary)
            if taxShare > 0 || tipShare > 0 {
                Text("incl. \(CurrencyFormatter.format(taxShare + tipShare, currencyCode: profile.currencyCode)) tax/tip")
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.1)))
    }

    private var addItemCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ADD LINE ITEM")
                .font(.caption2.weight(.bold))
                .tracking(1.1)
                .foregroundStyle(DuetTheme.textMuted)

            HStack(spacing: 10) {
                TextField("e.g. Matcha Oat Milk", text: $newItemName)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(DuetTheme.surfaceElevated))

                TextField("$0.00", text: $newItemAmountText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.plain)
                    .frame(width: 90)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(DuetTheme.surfaceElevated))
            }

            HStack(spacing: 6) {
                ForEach(ItemAssignment.allCases) { option in
                    let selected = newItemAssignment == option
                    Button {
                        newItemAssignment = option
                        DuetHaptics.tap()
                    } label: {
                        Text(option.displayName(for: profile))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(selected ? DuetTheme.mint : DuetTheme.surfaceElevated))
                    }
                }

                Spacer()

                Button {
                    addItem()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(DuetTheme.mint)
                }
            }
        }
        .duetCard()
    }

    private var itemsListCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ITEMS (\(lineItems.count))")
                .font(.caption2.weight(.bold))
                .tracking(1.1)
                .foregroundStyle(DuetTheme.textMuted)

            ForEach($lineItems) { $item in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Menu {
                            ForEach(ItemAssignment.allCases) { opt in
                                Button(opt.displayName(for: profile)) {
                                    item.assignment = opt
                                }
                            }
                        } label: {
                            Text(item.assignment.displayName(for: profile))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(DuetTheme.cyan)
                        }
                    }
                    Spacer()
                    Text(CurrencyFormatter.format(item.amount, currencyCode: profile.currencyCode))
                        .font(.subheadline.weight(.bold))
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
            Text("TAX & TIP (AUTO-PRORATED BY SUBTOTAL)")
                .font(.caption2.weight(.bold))
                .tracking(1.1)
                .foregroundStyle(DuetTheme.textMuted)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tax ($)")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                    TextField("0.00", text: $taxText)
                        .keyboardType(.decimalPad)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(DuetTheme.surfaceElevated))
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
                        .background(RoundedRectangle(cornerRadius: 10).fill(DuetTheme.surfaceElevated))
                        .onChange(of: tipText) { _, val in
                            tip = Decimal(string: val) ?? 0
                        }
                }
            }

            // Quick tip percentage presets
            HStack(spacing: 8) {
                Text("Quick tip:")
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textMuted)
                ForEach([15, 18, 20, 22], id: \.self) { pct in
                    Button("\(pct)%") {
                        let computed = CurrencyFormatter.roundCents(subtotal * Decimal(pct) / 100)
                        tip = computed
                        tipText = "\(computed)"
                        DuetHaptics.tap()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DuetTheme.mint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(DuetTheme.mint.opacity(0.14)))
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
