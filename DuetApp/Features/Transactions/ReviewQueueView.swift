import SwiftUI
import DuetCore

/// Clean swipe-to-review deck for approving expenses and adjusting splits in seconds.
struct ReviewQueueView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var dragOffset: CGSize = .zero

    private var queue: [DuetCore.Transaction] {
        model.unreviewedTransactions
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let current = queue.first {
                    Text("\(queue.count) remaining")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DuetTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(DuetTheme.surface))
                        .overlay(Capsule().strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))

                    Spacer()

                    reviewCard(for: current)
                        .offset(x: dragOffset.width, y: dragOffset.height * 0.12)
                        .rotationEffect(.degrees(Double(dragOffset.width / 22)))
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    dragOffset = value.translation
                                }
                                .onEnded { value in
                                    if value.translation.width > 110 {
                                        approve(current)
                                    } else if value.translation.width < -110 {
                                        quickSplit(current, mode: .even)
                                    }
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                        dragOffset = .zero
                                    }
                                }
                        )

                    Spacer()

                    VStack(spacing: 12) {
                        SectionLabel("Quick Split")

                        HStack(spacing: 8) {
                            quickActionPill(title: "50/50", icon: "equal") {
                                quickSplit(current, mode: .even)
                            }
                            quickActionPill(title: "Fair", icon: "percent") {
                                quickSplit(current, mode: .incomeProportional)
                            }
                            quickActionPill(title: "Solo", icon: "person") {
                                quickSplit(current, mode: .personal)
                            }
                            quickActionPill(title: "Treat", icon: "gift") {
                                quickSplit(current, mode: .treat)
                            }
                        }

                        Button {
                            approve(current)
                        } label: {
                            Text("Confirm")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                        }
                    }
                    .padding(.horizontal, 18)
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 48, weight: .light))
                            .foregroundStyle(DuetTheme.mint)
                        Text("All Caught Up")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("Every expense has been reviewed and split.")
                            .font(.subheadline)
                            .foregroundStyle(DuetTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button("Done") {
                            dismiss()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.canvas)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(Color.white))
                        .padding(.top, 8)
                    }
                }
            }
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Review Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private func reviewCard(for tx: DuetCore.Transaction) -> some View {
        let cat = model.category(for: tx.categoryId)
        let payer = model.profile.partner(for: tx.paidBy)
        let split = model.computedSplit(for: tx)

        return VStack(spacing: 18) {
            HStack {
                SplitModeBadge(mode: tx.split.mode)
                Spacer()
                Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            CategoryBadge(category: cat, size: 60)

            VStack(spacing: 4) {
                Text(tx.merchant)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(DuetTheme.textPrimary)
                    .multilineTextAlignment(.center)
                Text(cat.name)
                    .font(.footnote)
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            Text(model.formatCurrency(tx.amount))
                .font(.system(size: 38, weight: .bold))
                .tracking(-0.8)
                .monospacedDigit()
                .foregroundStyle(DuetTheme.textPrimary)

            HStack(spacing: 8) {
                PartnerChip(partner: payer, compact: false)
                if let acct = model.account(for: tx.accountId) {
                    Text(acct.name)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textMuted)
                }
            }

            Divider().overlay(DuetTheme.separator)

            HStack {
                Text("\(model.profile.partnerA.name): \(model.formatCurrency(split.partnerAShare))")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(DuetTheme.textSecondary)
                Spacer()
                Text("\(model.profile.partnerB.name): \(model.formatCurrency(split.partnerBShare))")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            Text("Swipe right to confirm · Swipe left for 50/50")
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(DuetTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(
                            dragOffset.width > 40 ? DuetTheme.mint : (dragOffset.width < -40 ? DuetTheme.cyan : DuetTheme.borderHighlight),
                            lineWidth: 1
                        )
                )
        )
        .shadow(color: Color.black.opacity(0.4), radius: 22, y: 10)
        .padding(.horizontal, 18)
    }

    private func quickActionPill(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(DuetTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(DuetTheme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
            )
        }
    }

    private func approve(_ tx: DuetCore.Transaction) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            model.markReviewed(id: tx.id, reviewed: true)
        }
        DuetHaptics.success()
    }

    private func quickSplit(_ tx: DuetCore.Transaction, mode: SplitMode) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            model.quickUpdateSplit(transactionId: tx.id, mode: mode)
        }
        DuetHaptics.success()
    }
}
