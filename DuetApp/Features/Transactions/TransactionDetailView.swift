import SwiftUI
import DuetCore

/// Detailed transaction view with split breakdown, itemized receipt table, quick split switcher,
/// and collaborative partner emoji reactions & notes.
struct TransactionDetailView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var tx: DuetCore.Transaction
    @State private var reactionComment = ""
    @State private var showReceiptEditor = false

    private let quickEmojis = ["❤️", "🔥", "😂", "👀", "🙌", "🍜"]

    init(transaction: DuetCore.Transaction) {
        _tx = State(initialValue: transaction)
    }

    private var split: ComputedSplit {
        model.computedSplit(for: tx)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headerCard

                if tx.kind == .expense {
                    splitBreakdownCard
                }

                if tx.split.mode == .itemizedReceipt && !tx.split.lineItems.isEmpty {
                    itemizedReceiptBreakdownCard
                }

                detailsEditCard

                reactionsCard

                Button(role: .destructive) {
                    model.deleteTransaction(id: tx.id)
                    DuetHaptics.warning()
                    dismiss()
                } label: {
                    Label("Delete Transaction", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 14).fill(DuetTheme.coral.opacity(0.14)))
                        .foregroundStyle(DuetTheme.coral)
                }
            }
            .padding(16)
        }
        .background(DuetTheme.canvas.ignoresSafeArea())
        .navigationTitle("Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    model.updateTransaction(tx)
                    dismiss()
                }
                .fontWeight(.bold)
                .foregroundStyle(DuetTheme.mint)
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
                    if newTotal > 0 { tx.amount = newTotal }
                    model.updateTransaction(tx)
                }
            )
        }
    }

    private var headerCard: some View {
        let cat = model.category(for: tx.categoryId)
        let payer = model.profile.partner(for: tx.paidBy)
        return VStack(spacing: 10) {
            CategoryBadge(category: cat, size: 58)
            Text(tx.merchant)
                .font(.title3.weight(.bold))
                .foregroundStyle(DuetTheme.textPrimary)
            Text(model.formatCurrency(tx.amount))
                .font(.system(size: 36, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tx.kind == .income ? DuetTheme.mint : DuetTheme.textPrimary)
            HStack(spacing: 8) {
                PartnerChip(partner: payer, compact: true)
                Text("•").foregroundStyle(DuetTheme.textMuted)
                Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
                if tx.kind == .expense {
                    SplitModeBadge(mode: tx.split.mode)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .duetCard()
    }

    private var splitBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("SPLIT BREAKDOWN")
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(DuetTheme.textMuted)
                Spacer()
                Menu {
                    ForEach([SplitMode.even, .incomeProportional, .customPercentage, .personal, .treat, .paidForPartner]) { mode in
                        Button("\(mode.emoji) \(mode.displayName)") {
                            tx.split.mode = mode
                            model.updateTransaction(tx)
                            DuetHaptics.tap()
                        }
                    }
                    Button("🧾 Itemized Receipt Editor") {
                        showReceiptEditor = true
                    }
                } label: {
                    Text("Change Split ▾")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DuetTheme.mint)
                }
            }

            if tx.split.mode == .customPercentage {
                VStack(spacing: 4) {
                    Slider(value: $tx.split.partnerAPercentage, in: 0...100, step: 5)
                        .tint(DuetTheme.lilac)
                        .onChange(of: tx.split.partnerAPercentage) { _, _ in
                            model.updateTransaction(tx)
                        }
                    HStack {
                        Text("\(model.profile.partnerA.name) \(Int(tx.split.partnerAPercentage))%")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color(hex: model.profile.partnerA.accentHex))
                        Spacer()
                        Text("\(model.profile.partnerB.name) \(100 - Int(tx.split.partnerAPercentage))%")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color(hex: model.profile.partnerB.accentHex))
                    }
                }
            }

            HStack(spacing: 12) {
                shareTile(partner: model.profile.partnerA, share: split.partnerAShare)
                shareTile(partner: model.profile.partnerB, share: split.partnerBShare)
            }

            if let debtor = split.debtor {
                let debtorName = model.profile.partner(for: debtor).name
                let creditorName = model.profile.partner(for: model.profile.otherRole(from: debtor)).name
                HStack {
                    Text("\(debtorName) owes \(creditorName) \(model.formatCurrency(split.owedAmount))")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DuetTheme.mint)
                    Spacer()
                    Toggle("Settled", isOn: $tx.split.isSettled)
                        .labelsHidden()
                        .tint(DuetTheme.mint)
                        .onChange(of: tx.split.isSettled) { _, _ in
                            model.updateTransaction(tx)
                        }
                }
                .padding(.top, 4)
            }
        }
        .duetCard(glow: DuetTheme.lilac)
    }

    private func shareTile(partner: Partner, share: Decimal) -> some View {
        let color = Color(hex: partner.accentHex)
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(partner.emoji) \(partner.name)'s cost")
                .font(.caption2)
                .foregroundStyle(DuetTheme.textSecondary)
            Text(model.formatCurrency(share))
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.11)))
    }

    private var itemizedReceiptBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ITEMIZED RECEIPT 🧾")
                .font(.caption2.weight(.bold))
                .tracking(1.1)
                .foregroundStyle(DuetTheme.textMuted)

            ForEach(tx.split.lineItems) { item in
                HStack {
                    Text(item.name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Spacer()
                    Text(item.assignment.displayName(for: model.profile))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(DuetTheme.cyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(DuetTheme.cyan.opacity(0.14)))
                    Text(model.formatCurrency(item.amount))
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                        .frame(width: 68, alignment: .trailing)
                }
            }

            if tx.split.receiptTax > 0 || tx.split.receiptTip > 0 {
                Divider().overlay(DuetTheme.borderSubtle)
                HStack {
                    Text("Prorated Tax + Tip")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                    Spacer()
                    Text(model.formatCurrency(tx.split.receiptTax + tx.split.receiptTip))
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.amber)
                }
            }
        }
        .duetCard(glow: DuetTheme.amber)
    }

    private var detailsEditCard: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Category")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
                Spacer()
                Picker("Category", selection: $tx.categoryId) {
                    ForEach(model.data.categories) { cat in
                        Text("\(cat.emoji) \(cat.name)").tag(cat.id)
                    }
                }
                .tint(DuetTheme.mint)
            }

            Divider().overlay(DuetTheme.borderSubtle)

            Toggle("Reviewed ✓", isOn: $tx.isReviewed)
                .font(.subheadline)
                .foregroundStyle(DuetTheme.textSecondary)
                .tint(DuetTheme.mint)

            Divider().overlay(DuetTheme.borderSubtle)

            TextField("Notes...", text: $tx.notes, axis: .vertical)
                .font(.subheadline)
                .foregroundStyle(DuetTheme.textPrimary)
        }
        .duetCard()
    }

    private var reactionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("COUPLE REACTIONS & NOTES")
                .font(.caption2.weight(.bold))
                .tracking(1.1)
                .foregroundStyle(DuetTheme.textMuted)

            HStack(spacing: 10) {
                ForEach(quickEmojis, id: \.self) { emoji in
                    Button {
                        let reaction = PartnerReaction(
                            partner: model.profile.activeUserRole,
                            emoji: emoji,
                            comment: reactionComment.isEmpty ? nil : reactionComment
                        )
                        tx.reactions.append(reaction)
                        model.addReaction(transactionId: tx.id, emoji: emoji, comment: reaction.comment)
                        reactionComment = ""
                        DuetHaptics.tap()
                    } label: {
                        Text(emoji)
                            .font(.title3)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(DuetTheme.surfaceElevated))
                    }
                }
            }

            TextField("Optional comment before tapping an emoji...", text: $reactionComment)
                .font(.caption)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(DuetTheme.surfaceElevated))

            ForEach(tx.reactions) { r in
                let partner = model.profile.partner(for: r.partner)
                HStack(spacing: 8) {
                    Text(r.emoji)
                    Text(partner.name)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(hex: partner.accentHex))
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
