import SwiftUI
import DuetCore

/// Detailed transaction view with split breakdown, itemized receipt table, quick split switcher,
/// and partner notes.
struct TransactionDetailView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var tx: DuetCore.Transaction
    @State private var noteDraft = ""
    @State private var selectedTagIcon = "bubble.left.fill"
    @State private var showReceiptEditor = false

    private let quickIcons = ["heart.fill", "hand.thumbsup.fill", "star.fill", "bookmark.fill", "bubble.left.fill"]

    init(transaction: DuetCore.Transaction) {
        _tx = State(initialValue: transaction)
    }

    private var split: ComputedSplit {
        model.computedSplit(for: tx)
    }

    var body: some View {
        ScrollView {
            if model.isMasked(tx) {
                privateSoloDetailView
                    .padding(16)
            } else {
                VStack(spacing: 14) {
                    headerCard

                    if tx.kind == .expense {
                        splitBreakdownCard
                    }

                    if tx.split.mode == .itemizedReceipt && !tx.split.lineItems.isEmpty {
                        itemizedReceiptBreakdownCard
                    }

                    detailsEditCard

                    partnerNotesCard

                    Button(role: .destructive) {
                        model.deleteTransaction(id: tx.id)
                        DuetHaptics.warning()
                        dismiss()
                    } label: {
                        Label("Delete Transaction", systemImage: "trash")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DuetTheme.coral.opacity(0.12)))
                            .foregroundStyle(DuetTheme.coral)
                    }
                }
                .padding(16)
            }
        }
        .background(DuetTheme.canvas.ignoresSafeArea())
        .navigationTitle(model.isMasked(tx) ? "Private Expense" : "Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    if !model.isMasked(tx) {
                        model.updateTransaction(tx)
                    }
                    dismiss()
                }
                .fontWeight(.semibold)
                .foregroundStyle(Color.white)
            }
        }
        .sheet(isPresented: $showReceiptEditor) {
            ItemizedReceiptSheet(
                profile: model.profile,
                lineItems: $tx.split.lineItems,
                tax: $tx.split.receiptTax,
                tip: $tx.split.receiptTip,
                onApplyTotal: { newTotal in
                    tx.split.mode = .itemizedReceipt
                    tx.isReviewed = true
                    if newTotal > 0 { tx.amount = newTotal }
                    model.updateTransaction(tx)
                }
            )
        }
    }

    private var privateSoloDetailView: some View {
        let payer = model.profile.partner(for: tx.paidBy)
        return VStack(spacing: 16) {
            VStack(spacing: 12) {
                SymbolBadge(systemName: "lock.fill", tint: DuetTheme.textSecondary, size: 54)
                Text("Private Solo Expense")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text(model.formatCurrency(tx.amount))
                    .font(.system(size: 34, weight: .bold))
                    .tracking(-0.6)
                    .monospacedDigit()
                    .foregroundStyle(DuetTheme.textPrimary)
                HStack(spacing: 8) {
                    PartnerChip(partner: payer, compact: true)
                    Text("·").foregroundStyle(DuetTheme.textMuted)
                    Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity)
            .duetCard(padding: 22)

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Private")
                Text("Details hidden by \(payer.name).")
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .duetCard()
        }
    }

    private var headerCard: some View {
        let cat = model.category(for: tx.categoryId)
        let payer = model.profile.partner(for: tx.paidBy)
        return VStack(spacing: 10) {
            CategoryBadge(category: cat, size: 52)
            Text(tx.merchant)
                .font(.title3.weight(.semibold))
                .foregroundStyle(DuetTheme.textPrimary)
            Text(model.formatCurrency(tx.amount))
                .font(.system(size: 34, weight: .bold))
                .tracking(-0.6)
                .monospacedDigit()
                .foregroundStyle(
                    tx.kind == .income ? DuetTheme.mint
                        : (tx.kind == .transfer ? DuetTheme.textSecondary : DuetTheme.textPrimary)
                )
            HStack(spacing: 8) {
                PartnerChip(partner: payer, compact: true)
                Text("·").foregroundStyle(DuetTheme.textMuted)
                Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
                if tx.kind == .expense {
                    SplitModeBadge(
                        mode: tx.split.mode,
                        isReviewed: tx.isReviewed || cat.isExcludedFromBudget
                    )
                } else if tx.kind == .transfer {
                    Text(cat.name)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color(hex: cat.colorHex))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Color(hex: cat.colorHex).opacity(0.14)))
                }
            }
            if tx.isPending {
                Text("Pending")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(DuetTheme.textMuted)
            } else if tx.kind == .transfer || (cat.isExcludedFromBudget && !cat.isIncome) {
                Text("Excluded from spending")
                    .font(.caption2)
                    .foregroundStyle(DuetTheme.textMuted)
            }
        }
        .frame(maxWidth: .infinity)
        .duetCard(padding: 20)
    }

    private var splitBreakdownCard: some View {
        let meRole = model.profile.activeUserRole
        let otherRole = model.profile.otherRole(from: meRole)
        let otherPartner = model.profile.partner(for: otherRole)
        let otherAccent = Color(hex: otherPartner.accentHex)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(tx.isReviewed ? "Split Breakdown" : "Unsorted Expense")
                Spacer()
                Menu {
                    ForEach([SplitMode.even, .customPercentage, .exactAmounts, .personal, .paidForPartner, .treat]) { mode in
                        Button {
                            tx.split.mode = mode
                            tx.isReviewed = true
                            if mode == .exactAmounts && tx.split.partnerAExactAmount == 0 && tx.split.partnerBExactAmount == 0 {
                                let half = CurrencyFormatter.roundCents(tx.amount / 2)
                                tx.split.partnerAExactAmount = half
                                tx.split.partnerBExactAmount = CurrencyFormatter.roundCents(tx.amount - half)
                            }
                            model.updateTransaction(tx)
                            DuetHaptics.tap()
                        } label: {
                            Label(mode.displayName, systemImage: mode.iconName)
                        }
                    }
                    Button {
                        showReceiptEditor = true
                    } label: {
                        Label("Itemize Receipt", systemImage: "list.bullet.rectangle")
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(tx.isReviewed ? "Change" : "Custom")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DuetTheme.textPrimary)
                }
            }

            if !tx.isReviewed {
                HStack(spacing: 8) {
                    Button {
                        tx.split = SplitConfiguration(
                            mode: SplitEngine.soloSplitMode(forOwner: otherRole, paidBy: tx.paidBy)
                        )
                        tx.isReviewed = true
                        model.updateTransaction(tx)
                        DuetHaptics.success()
                    } label: {
                        Text(otherPartner.name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(otherAccent))
                    }

                    Button {
                        tx.split = SplitConfiguration(mode: .even)
                        tx.isReviewed = true
                        model.updateTransaction(tx)
                        DuetHaptics.success()
                    } label: {
                        Text("50/50")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.mint))
                    }

                    Button {
                        tx.split = SplitConfiguration(
                            mode: SplitEngine.soloSplitMode(forOwner: meRole, paidBy: tx.paidBy)
                        )
                        tx.isReviewed = true
                        model.updateTransaction(tx)
                        DuetHaptics.success()
                    } label: {
                        Text("Myself")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white))
                    }
                }
            } else {
                if tx.split.mode == .customPercentage {
                    VStack(spacing: 4) {
                        Slider(value: $tx.split.partnerAPercentage, in: 0...100, step: 5)
                            .tint(Color.white)
                            .onChange(of: tx.split.partnerAPercentage) { _, _ in
                                model.updateTransaction(tx)
                            }
                        HStack {
                            Text("\(model.profile.partnerA.name) \(Int(tx.split.partnerAPercentage))%")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(DuetTheme.textSecondary)
                            Spacer()
                            Text("\(model.profile.partnerB.name) \(100 - Int(tx.split.partnerAPercentage))%")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                    }
                } else if tx.split.mode == .exactAmounts {
                    HStack(spacing: 10) {
                        exactAmountInput(
                            title: model.profile.partnerA.name,
                            value: Binding(
                                get: { tx.split.partnerAExactAmount },
                                set: { newVal in
                                    tx.split.partnerAExactAmount = max(0, newVal)
                                    tx.split.partnerBExactAmount = max(0, CurrencyFormatter.roundCents(tx.amount - tx.split.partnerAExactAmount))
                                    model.updateTransaction(tx)
                                }
                            )
                        )
                        exactAmountInput(
                            title: model.profile.partnerB.name,
                            value: Binding(
                                get: { tx.split.partnerBExactAmount },
                                set: { newVal in
                                    tx.split.partnerBExactAmount = max(0, newVal)
                                    tx.split.partnerAExactAmount = max(0, CurrencyFormatter.roundCents(tx.amount - tx.split.partnerBExactAmount))
                                    model.updateTransaction(tx)
                                }
                            )
                        )
                    }
                }

                HStack(spacing: 10) {
                    shareTile(partner: model.profile.partnerA, share: split.partnerAShare)
                    shareTile(partner: model.profile.partnerB, share: split.partnerBShare)
                }

                if let debtor = split.debtor {
                    let debtorName = model.profile.partner(for: debtor).name
                    let creditorName = model.profile.partner(for: model.profile.otherRole(from: debtor)).name
                    Divider().overlay(DuetTheme.separator)
                    HStack {
                        Text("\(debtorName) owes \(creditorName) \(model.formatCurrency(split.owedAmount))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DuetTheme.mint)
                        Spacer()
                        Toggle("Settled", isOn: $tx.split.isSettled)
                            .labelsHidden()
                            .tint(DuetTheme.mint)
                            .onChange(of: tx.split.isSettled) { _, _ in
                                model.updateTransaction(tx)
                            }
                    }
                }
            }
        }
        .duetCard()
    }

    private func exactAmountInput(title: String, value: Binding<Decimal>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(DuetTheme.textSecondary)
            TextField("0.00", value: value, format: .number)
                .keyboardType(.decimalPad)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(DuetTheme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func shareTile(partner: Partner, share: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                PartnerAvatar(partner: partner, size: 18)
                Text(partner.name)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(DuetTheme.textSecondary)
            }
            Text(model.formatCurrency(share))
                .font(.headline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(DuetTheme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DuetTheme.surfaceElevated))
    }

    private var itemizedReceiptBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Itemized Receipt")
                Spacer()
                Button("Edit") {
                    showReceiptEditor = true
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(DuetTheme.textSecondary)
            }

            ForEach(tx.split.lineItems) { item in
                HStack {
                    Text(item.name)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Spacer()
                    Text(item.assignment.displayName(for: model.profile))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(DuetTheme.textSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(DuetTheme.surfaceElevated))
                    Text(model.formatCurrency(item.amount))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                        .frame(width: 66, alignment: .trailing)
                }
            }

            if tx.split.receiptTax > 0 || tx.split.receiptTip > 0 {
                Divider().overlay(DuetTheme.separator)
                HStack {
                    Text("Prorated Tax & Tip")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                    Spacer()
                    Text(model.formatCurrency(tx.split.receiptTax + tx.split.receiptTip))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                }
            }
        }
        .duetCard()
    }

    private var detailsEditCard: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Type")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
                Spacer()
                Picker("Type", selection: $tx.kind) {
                    ForEach(TransactionKind.allCases) { k in
                        Text(k.displayName).tag(k)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
                .onChange(of: tx.kind) { _, newKind in
                    let currentCat = model.category(for: tx.categoryId)
                    if newKind == .transfer {
                        if currentCat.group != .transfers {
                            tx.categoryId = DefaultCategories.transferId
                        }
                        tx.isReviewed = true
                    } else if newKind == .income {
                        if !currentCat.isIncome {
                            tx.categoryId = DefaultCategories.paycheckId
                        }
                        tx.isReviewed = true
                    } else if currentCat.isIncome || currentCat.group == .transfers {
                        tx.categoryId = DefaultCategories.otherId
                    }
                }
            }

            Divider().overlay(DuetTheme.separator)

            HStack {
                Text("Category")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
                Spacer()
                Picker("Category", selection: $tx.categoryId) {
                    ForEach(model.data.categories) { cat in
                        Text(cat.name).tag(cat.id)
                    }
                }
                .tint(DuetTheme.textPrimary)
                .onChange(of: tx.categoryId) { _, newCatId in
                    let selectedCat = model.category(for: newCatId)
                    if selectedCat.isIncome {
                        tx.kind = .income
                        tx.isReviewed = true
                    } else if selectedCat.group == .transfers || selectedCat.isExcludedFromBudget {
                        tx.kind = .transfer
                        tx.isReviewed = true
                    } else if tx.kind != .expense {
                        tx.kind = .expense
                    }
                }
            }

            Divider().overlay(DuetTheme.separator)

            Toggle("Sorted", isOn: $tx.isReviewed)
                .font(.subheadline)
                .foregroundStyle(DuetTheme.textSecondary)
                .tint(DuetTheme.mint)

            Divider().overlay(DuetTheme.separator)

            TextField("Notes", text: $tx.notes, axis: .vertical)
                .font(.subheadline)
                .foregroundStyle(DuetTheme.textPrimary)
        }
        .duetCard()
    }

    private var partnerNotesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Partner Notes")

            HStack(spacing: 8) {
                ForEach(quickIcons, id: \.self) { icon in
                    let active = selectedTagIcon == icon
                    Button {
                        selectedTagIcon = icon
                        DuetHaptics.tap()
                    } label: {
                        Image(systemName: icon)
                            .font(.caption)
                            .foregroundStyle(active ? DuetTheme.canvas : DuetTheme.textSecondary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(active ? Color.white : DuetTheme.surfaceElevated))
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("Leave a note for your partner...", text: $noteDraft)
                    .font(.caption)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))

                Button("Post") {
                    let clean = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    let reaction = PartnerReaction(
                        partner: model.profile.activeUserRole,
                        iconName: selectedTagIcon,
                        comment: clean.isEmpty ? nil : clean
                    )
                    tx.reactions.append(reaction)
                    model.addReaction(transactionId: tx.id, iconName: selectedTagIcon, comment: reaction.comment)
                    noteDraft = ""
                    DuetHaptics.tap()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(DuetTheme.canvas)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white))
            }

            ForEach(tx.reactions) { r in
                let partner = model.profile.partner(for: r.partner)
                HStack(spacing: 8) {
                    Image(systemName: r.iconName)
                        .font(.caption2)
                        .foregroundStyle(Color(hex: partner.accentHex))
                    Text(partner.name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    if let comment = r.comment {
                        Text(comment)
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    Spacer()
                }
            }
        }
        .duetCard()
    }
}
