import SwiftUI
import DuetCore

/// Tinder-style Swipe-to-Sort deck:
/// - Swipe Left  -> Split 50/50
/// - Swipe Right -> Solo (keep personal)
/// Includes stacked card depth, directional stamp overlays, one-tap Undo, partner filter, and Fair/Treat/Receipt actions.
struct ReviewQueueView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var partnerFilter: HouseholdLens = .ours
    @State private var dragOffset: CGSize = .zero
    @State private var isAnimatingCardOut = false
    @State private var undoStack: [DuetCore.Transaction] = []
    @State private var receiptTarget: DuetCore.Transaction?
    @State private var receiptItems: [ReceiptLineItem] = []
    @State private var receiptTax: Decimal = 0
    @State private var receiptTip: Decimal = 0

    private let swipeThreshold: CGFloat = 105

    private var queue: [DuetCore.Transaction] {
        model.unreviewedTransactions.filter { tx in
            switch partnerFilter {
            case .ours: return true
            case .partnerA: return tx.paidBy == .partnerA
            case .partnerB: return tx.paidBy == .partnerB
            }
        }
    }

    private var leftProgress: Double {
        min(max(Double(-dragOffset.width) / Double(swipeThreshold), 0), 1)
    }

    private var rightProgress: Double {
        min(max(Double(dragOffset.width) / Double(swipeThreshold), 0), 1)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Filter by partner or sort all together
                HStack {
                    LensSwitcherPill(lens: $partnerFilter, profile: model.profile)
                    Spacer()
                    if !queue.isEmpty {
                        Text("\(queue.count) left")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)

                if let current = queue.first {
                    Spacer(minLength: 8)

                    // Stacked card deck
                    ZStack {
                        if queue.count > 1 {
                            let nextTx = queue[1]
                            let dragLift = max(leftProgress, rightProgress)
                            swipeCard(for: nextTx, isTopCard: false)
                                .scaleEffect(0.94 + (0.06 * dragLift))
                                .offset(y: 14 - (14 * dragLift))
                                .opacity(0.55 + (0.45 * dragLift))
                                .allowsHitTesting(false)
                        }

                        swipeCard(for: current, isTopCard: true)
                            .id(current.id)
                            .offset(x: dragOffset.width, y: dragOffset.height * 0.14)
                            .rotationEffect(.degrees(Double(dragOffset.width / 18)))
                            .gesture(
                                DragGesture()
                                    .onChanged { value in
                                        guard !isAnimatingCardOut else { return }
                                        dragOffset = value.translation
                                    }
                                    .onEnded { value in
                                        guard !isAnimatingCardOut else { return }
                                        if value.translation.width <= -swipeThreshold {
                                            commitSwipe(current, mode: .even, direction: -1)
                                        } else if value.translation.width >= swipeThreshold {
                                            commitSwipe(current, mode: .personal, direction: 1)
                                        } else {
                                            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                                                dragOffset = .zero
                                            }
                                        }
                                    }
                            )
                    }
                    .padding(.horizontal, 18)

                    Spacer(minLength: 8)

                    // Primary Tinder-style action dock: 50/50 (left) · Undo · Solo (right)
                    VStack(spacing: 12) {
                        HStack(spacing: 14) {
                            Button {
                                commitSwipe(current, mode: .even, direction: -1)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "arrow.left")
                                        .font(.caption.weight(.bold))
                                    Text("50/50 Split")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DuetTheme.mint))
                            }
                            .disabled(isAnimatingCardOut)

                            Button {
                                undoLastSwipe()
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(undoStack.isEmpty ? DuetTheme.textMuted : DuetTheme.textPrimary)
                                    .frame(width: 48, height: 48)
                                    .background(
                                        Circle()
                                            .fill(DuetTheme.surface)
                                            .overlay(Circle().strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                                    )
                            }
                            .disabled(undoStack.isEmpty || isAnimatingCardOut)

                            Button {
                                commitSwipe(current, mode: .personal, direction: 1)
                            } label: {
                                HStack(spacing: 8) {
                                    Text("Solo")
                                        .font(.subheadline.weight(.semibold))
                                    Image(systemName: "arrow.right")
                                        .font(.caption.weight(.bold))
                                }
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                            }
                            .disabled(isAnimatingCardOut)
                        }

                        // Secondary quick modes for edge cases
                        HStack(spacing: 8) {
                            secondaryModeButton(title: "Fair Split", icon: "percent") {
                                commitSwipe(current, mode: .incomeProportional, direction: -1)
                            }
                            secondaryModeButton(title: "On Me", icon: "gift") {
                                commitSwipe(current, mode: .treat, direction: 1)
                            }
                            secondaryModeButton(title: "Itemize", icon: "list.bullet.rectangle") {
                                receiptTarget = current
                                receiptItems = current.split.lineItems
                                receiptTax = current.split.receiptTax
                                receiptTip = current.split.receiptTip
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                } else {
                    Spacer()
                    VStack(spacing: 14) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 48, weight: .light))
                            .foregroundStyle(DuetTheme.mint)
                        Text("All Sorted")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text(partnerFilter == .ours
                             ? "Every logged expense has been sorted as split or solo."
                             : "All expenses for \(partnerFilter.displayName(for: model.profile)) are sorted.")
                            .font(.subheadline)
                            .foregroundStyle(DuetTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)

                        HStack(spacing: 10) {
                            if !undoStack.isEmpty {
                                Button("Undo Last") {
                                    undoLastSwipe()
                                }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DuetTheme.textPrimary)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(DuetTheme.surfaceElevated))
                            }

                            Button("Done") {
                                dismiss()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .padding(.horizontal, 28)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.white))
                        }
                        .padding(.top, 6)
                    }
                    Spacer()
                }
            }
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Swipe to Sort")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .sheet(item: $receiptTarget) { target in
                ItemizedReceiptSheet(
                    profile: model.profile,
                    lineItems: $receiptItems,
                    tax: $receiptTax,
                    tip: $receiptTip,
                    onApplyTotal: { newTotal in
                        var updated = target
                        undoStack.append(target)
                        updated.split.mode = .itemizedReceipt
                        updated.split.lineItems = receiptItems
                        updated.split.receiptTax = receiptTax
                        updated.split.receiptTip = receiptTip
                        if newTotal > 0 { updated.amount = newTotal }
                        updated.isReviewed = true
                        model.updateTransaction(updated)
                        DuetHaptics.success()
                    }
                )
            }
        }
    }

    // MARK: - Swipe Card

    private func swipeCard(for tx: DuetCore.Transaction, isTopCard: Bool) -> some View {
        let cat = model.category(for: tx.categoryId)
        let payer = model.profile.partner(for: tx.paidBy)
        let halfAmount = CurrencyFormatter.roundCents(tx.amount / 2)

        let borderColor: Color = {
            guard isTopCard else { return DuetTheme.borderSubtle }
            if leftProgress > 0.15 { return DuetTheme.mint.opacity(0.35 + 0.65 * leftProgress) }
            if rightProgress > 0.15 { return Color.white.opacity(0.3 + 0.7 * rightProgress) }
            return DuetTheme.borderHighlight
        }()

        return ZStack(alignment: .top) {
            VStack(spacing: 18) {
                HStack {
                    PartnerChip(partner: payer, compact: false)
                    Spacer()
                    Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }

                Spacer(minLength: 4)

                CategoryBadge(category: cat, size: 62)

                VStack(spacing: 5) {
                    Text(tx.merchant)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                        .multilineTextAlignment(.center)
                    Text(cat.name)
                        .font(.footnote)
                        .foregroundStyle(DuetTheme.textSecondary)
                }

                Text(model.formatCurrency(tx.amount))
                    .font(.system(size: 42, weight: .bold))
                    .tracking(-1)
                    .monospacedDigit()
                    .foregroundStyle(DuetTheme.textPrimary)

                if !tx.notes.isEmpty {
                    Text(tx.notes)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 12)
                }

                if let acct = model.account(for: tx.accountId) {
                    Text(acct.name)
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textMuted)
                }

                Spacer(minLength: 4)

                Divider().overlay(DuetTheme.separator)

                HStack {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.left")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(DuetTheme.mint)
                        Text("50/50 (\(model.formatCurrency(halfAmount)) each)")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    Spacer()
                    HStack(spacing: 5) {
                        Text("Solo (\(payer.name))")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.white)
                    }
                }
            }
            .padding(22)

            // Directional Tinder-style stamp overlays
            if isTopCard {
                HStack {
                    // Swipe Right -> SOLO stamp (top-left)
                    Text("SOLO")
                        .font(.system(size: 15, weight: .bold))
                        .tracking(1.4)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(DuetTheme.canvas.opacity(0.85))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white, lineWidth: 1.5))
                        )
                        .rotationEffect(.degrees(-12))
                        .opacity(rightProgress)

                    Spacer()

                    // Swipe Left -> 50/50 stamp (top-right)
                    Text("50/50 SPLIT")
                        .font(.system(size: 15, weight: .bold))
                        .tracking(1.4)
                        .foregroundStyle(DuetTheme.mint)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(DuetTheme.canvas.opacity(0.85))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DuetTheme.mint, lineWidth: 1.5))
                        )
                        .rotationEffect(.degrees(12))
                        .opacity(leftProgress)
                }
                .padding(.top, 64)
                .padding(.horizontal, 20)
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 370, maxHeight: 430)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(DuetTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1.25)
                )
        )
        .shadow(color: Color.black.opacity(0.42), radius: 22, y: 12)
    }

    private func secondaryModeButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(DuetTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(DuetTheme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
            )
        }
        .disabled(isAnimatingCardOut)
    }

    // MARK: - Actions

    private func commitSwipe(_ tx: DuetCore.Transaction, mode: SplitMode, direction: CGFloat) {
        guard !isAnimatingCardOut else { return }
        isAnimatingCardOut = true
        undoStack.append(tx)
        DuetHaptics.medium()

        withAnimation(.easeIn(duration: 0.2)) {
            dragOffset = CGSize(width: direction * 520, height: 24)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.19) {
            model.quickUpdateSplit(transactionId: tx.id, mode: mode)
            dragOffset = .zero
            isAnimatingCardOut = false
        }
    }

    private func undoLastSwipe() {
        guard let previous = undoStack.popLast() else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            model.updateTransaction(previous)
        }
        DuetHaptics.tap()
    }
}
