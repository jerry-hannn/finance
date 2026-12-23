import SwiftUI
import DuetCore

/// Copilot-inspired + Tinder-style swipe-to-review deck for approving expenses and splitting in seconds.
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
                    Text("\(queue.count) left to review")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DuetTheme.amber)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(DuetTheme.amber.opacity(0.15)))

                    Spacer()

                    reviewCard(for: current)
                        .offset(x: dragOffset.width, y: dragOffset.height * 0.15)
                        .rotationEffect(.degrees(Double(dragOffset.width / 18)))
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
                                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                                        dragOffset = .zero
                                    }
                                }
                        )

                    Spacer()

                    VStack(spacing: 12) {
                        Text("QUICK SPLIT & APPROVE")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)

                        HStack(spacing: 8) {
                            quickActionPill(title: "50/50", emoji: "⚖️", color: DuetTheme.mint) {
                                quickSplit(current, mode: .even)
                            }
                            quickActionPill(title: "Fair", emoji: "💫", color: DuetTheme.cyan) {
                                quickSplit(current, mode: .incomeProportional)
                            }
                            quickActionPill(title: "Solo", emoji: "👤", color: DuetTheme.textSecondary) {
                                quickSplit(current, mode: .personal)
                            }
                            quickActionPill(title: "Treat", emoji: "💝", color: DuetTheme.coral) {
                                quickSplit(current, mode: .treat)
                            }
                        }

                        Button {
                            approve(current)
                        } label: {
                            Label("Looks Good — Confirm ✓", systemImage: "checkmark.circle.fill")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(RoundedRectangle(cornerRadius: 16).fill(DuetTheme.mint))
                        }
                    }
                    .padding(.horizontal, 16)
                } else {
                    VStack(spacing: 14) {
                        Text("✨")
                            .font(.system(size: 64))
                        Text("Inbox Zero!")
                            .font(.title.weight(.black))
                            .foregroundStyle(DuetTheme.mint)
                        Text("Every expense is reviewed, categorized, and split cleanly.")
                            .font(.subheadline)
                            .foregroundStyle(DuetTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button("Back to Duet") {
                            dismiss()
                        }
                        .font(.headline.weight(.bold))
                        .foregroundStyle(DuetTheme.canvas)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(DuetTheme.mint))
                        .padding(.top, 8)
                    }
                }
            }
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Quick Review")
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

            CategoryBadge(category: cat, size: 70)

            VStack(spacing: 6) {
                Text(tx.merchant)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                    .multilineTextAlignment(.center)
                Text(cat.name)
                    .font(.subheadline)
                    .foregroundStyle(Color(hex: cat.colorHex))
            }

            Text(model.formatCurrency(tx.amount))
                .font(.system(size: 42, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DuetTheme.textPrimary)

            HStack(spacing: 10) {
                PartnerChip(partner: payer, compact: false)
                if let acct = model.account(for: tx.accountId) {
                    Text(acct.name)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textMuted)
                }
            }

            Divider().overlay(DuetTheme.borderSubtle)

            HStack {
                Text("\(model.profile.partnerA.name): \(model.formatCurrency(split.partnerAShare))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(hex: model.profile.partnerA.accentHex))
                Spacer()
                Text("\(model.profile.partnerB.name): \(model.formatCurrency(split.partnerBShare))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(hex: model.profile.partnerB.accentHex))
            }

            Text("Swipe right to confirm →  •  ← Swipe left for 50/50")
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(DuetTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(
                            dragOffset.width > 40 ? DuetTheme.mint : (dragOffset.width < -40 ? DuetTheme.cyan : DuetTheme.borderHighlight),
                            lineWidth: 1.5
                        )
                )
        )
        .shadow(color: Color.black.opacity(0.35), radius: 20, y: 10)
        .padding(.horizontal, 20)
    }

    private func quickActionPill(title: String, emoji: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(emoji)
                Text(title)
                    .font(.caption2.weight(.bold))
            }
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.14)))
        }
    }

    private func approve(_ tx: DuetCore.Transaction) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            model.markReviewed(id: tx.id, reviewed: true)
        }
        DuetHaptics.success()
    }

    private func quickSplit(_ tx: DuetCore.Transaction, mode: SplitMode) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            model.quickUpdateSplit(transactionId: tx.id, mode: mode)
        }
        DuetHaptics.success()
    }
}
