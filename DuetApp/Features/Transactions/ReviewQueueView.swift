import SwiftUI
import DuetCore

/// 3-way Swipe-to-Sort deck supporting Authorized User cards:
/// - Swipe Left  -> Other partner's solo expense (100% IOU if paid on your card)
/// - Swipe Right -> Myself / solo expense (100% IOU if paid on partner's AU card)
/// - Swipe Up    -> 50/50 Split
/// Includes Skip, Custom split/re-categorize/non-expense sheet, Undo, and Re-sort past expenses.
struct ReviewQueueView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var partnerFilter: HouseholdLens = .ours
    @State private var dragOffset: CGSize = .zero
    @State private var isAnimatingCardOut = false
    @State private var undoStack: [UndoAction] = []
    @State private var skippedIds: [UUID] = []

    @State private var customTarget: DuetCore.Transaction?
    @State private var showRequeueConfirm = false
    @State private var pendingRequeueMonthOnly = true
    @State private var showDropOlderConfirm = false

    private let horizontalThreshold: CGFloat = 100
    private let upThreshold: CGFloat = 95

    private var currentMonthStart: Date {
        DateHelpers.startOfMonth()
    }

    private var currentMonthStartShort: String {
        currentMonthStart.formatted(.dateTime.month(.abbreviated).day())
    }

    private enum SwipeDirection {
        case left
        case right
        case up
        case skip
    }

    private enum UndoAction {
        case restoredTransaction(DuetCore.Transaction)
        case unskipped(UUID)
    }

    private var meRole: PartnerRole {
        model.profile.activeUserRole
    }

    private var otherRole: PartnerRole {
        model.profile.otherRole(from: meRole)
    }

    private var mePartner: Partner {
        model.profile.partner(for: meRole)
    }

    private var otherPartner: Partner {
        model.profile.partner(for: otherRole)
    }

    private var allUnreviewedForFilter: [DuetCore.Transaction] {
        model.unreviewedTransactions.filter { tx in
            switch partnerFilter {
            case .ours: return true
            case .partnerA: return tx.paidBy == .partnerA
            case .partnerB: return tx.paidBy == .partnerB
            }
        }
    }

    private var skippedIdSet: Set<UUID> {
        Set(skippedIds)
    }

    private var queue: [DuetCore.Transaction] {
        allUnreviewedForFilter.filter { !skippedIdSet.contains($0.id) }
    }

    private var skippedInCurrentFilterCount: Int {
        allUnreviewedForFilter.filter { skippedIdSet.contains($0.id) }.count
    }

    private var isUpwardDominant: Bool {
        dragOffset.height < -18 && abs(dragOffset.height) > abs(dragOffset.width) * 0.9
    }

    private var upProgress: Double {
        guard isUpwardDominant else { return 0 }
        return min(max(Double(-dragOffset.height) / Double(upThreshold), 0), 1)
    }

    private var leftProgress: Double {
        guard !isUpwardDominant, dragOffset.width < 0 else { return 0 }
        return min(max(Double(-dragOffset.width) / Double(horizontalThreshold), 0), 1)
    }

    private var rightProgress: Double {
        guard !isUpwardDominant, dragOffset.width > 0 else { return 0 }
        return min(max(Double(dragOffset.width) / Double(horizontalThreshold), 0), 1)
    }

    var body: some View {
        let reviewedMonthCount = model.reviewedSortableExpensesCount(in: model.selectedMonth)
        let reviewedAllCount = model.reviewedSortableExpensesCount(in: nil)
        let olderUnreviewedCount = model.unreviewedExpensesCountBefore(currentMonthStart)
        let olderTotalCount = model.countTransactionsBefore(currentMonthStart)

        NavigationStack {
            VStack(spacing: 14) {
                // Filter by cardholder or sort all together
                HStack {
                    LensSwitcherPill(lens: $partnerFilter, profile: model.profile)
                    Spacer()
                    if !queue.isEmpty {
                        HStack(spacing: 6) {
                            Text("\(queue.count) left")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(DuetTheme.textSecondary)
                            if skippedInCurrentFilterCount > 0 {
                                Text("· \(skippedInCurrentFilterCount) skipped")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(DuetTheme.textMuted)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)

                if olderUnreviewedCount > 0 {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar.badge.minus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.amber)
                        Text("\(olderUnreviewedCount) unsorted from before \(currentMonthStartShort)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            showDropOlderConfirm = true
                            DuetHaptics.tap()
                        } label: {
                            Text("Drop Older")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(DuetTheme.surfaceElevated)
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(DuetTheme.borderHighlight, lineWidth: 0.75)
                                )
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(DuetTheme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75)
                    )
                    .padding(.horizontal, 18)
                }

                if let current = queue.first {
                    Spacer(minLength: 4)

                    // Stacked 3-way card deck
                    ZStack {
                        if queue.count > 1 {
                            let nextTx = queue[1]
                            let dragLift = max(upProgress, max(leftProgress, rightProgress))
                            swipeCard(for: nextTx, isTopCard: false)
                                .scaleEffect(0.94 + (0.06 * dragLift))
                                .offset(y: 14 - (14 * dragLift))
                                .opacity(0.55 + (0.45 * dragLift))
                                .allowsHitTesting(false)
                        }

                        swipeCard(for: current, isTopCard: true)
                            .id(current.id)
                            .offset(
                                x: dragOffset.width,
                                y: dragOffset.height < 0 ? dragOffset.height * 0.85 : dragOffset.height * 0.18
                            )
                            .rotationEffect(.degrees(upProgress > 0.35 ? 0 : Double(dragOffset.width / 18)))
                            .gesture(
                                DragGesture()
                                    .onChanged { value in
                                        guard !isAnimatingCardOut else { return }
                                        dragOffset = value.translation
                                    }
                                    .onEnded { value in
                                        guard !isAnimatingCardOut else { return }
                                        let dx = value.translation.width
                                        let dy = value.translation.height
                                        let upDominant = dy < -18 && abs(dy) > abs(dx) * 0.9

                                        if upDominant && dy <= -upThreshold {
                                            commitSplitMode(current, mode: .even, direction: .up)
                                        } else if !upDominant && dx <= -horizontalThreshold {
                                            commitAssignOwner(current, ownerRole: otherRole, direction: .left)
                                        } else if !upDominant && dx >= horizontalThreshold {
                                            commitAssignOwner(current, ownerRole: meRole, direction: .right)
                                        } else {
                                            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                                                dragOffset = .zero
                                            }
                                        }
                                    }
                            )
                    }
                    .padding(.horizontal, 18)

                    Spacer(minLength: 4)

                    // Primary 3-way action dock: Left (Other) · Up (50/50) · Right (Myself)
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Button {
                                commitAssignOwner(current, ownerRole: otherRole, direction: .left)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.left")
                                        .font(.caption2.weight(.bold))
                                    Text(otherPartner.name)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color(hex: otherPartner.accentHex))
                                )
                            }
                            .disabled(isAnimatingCardOut)

                            Button {
                                commitSplitMode(current, mode: .even, direction: .up)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.up")
                                        .font(.caption2.weight(.bold))
                                    Text("50/50")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(DuetTheme.mint)
                                )
                            }
                            .disabled(isAnimatingCardOut)

                            Button {
                                commitAssignOwner(current, ownerRole: meRole, direction: .right)
                            } label: {
                                HStack(spacing: 5) {
                                    Text("Myself")
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Image(systemName: "arrow.right")
                                        .font(.caption2.weight(.bold))
                                }
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color.white)
                                )
                            }
                            .disabled(isAnimatingCardOut)
                        }

                        // Secondary controls: Undo · Skip · Custom · On Me
                        HStack(spacing: 8) {
                            secondaryModeButton(
                                title: "Undo",
                                icon: "arrow.uturn.backward",
                                disabled: undoStack.isEmpty
                            ) {
                                undoLastAction()
                            }

                            secondaryModeButton(title: "Skip", icon: "forward") {
                                commitSkip(current)
                            }

                            secondaryModeButton(title: "Custom", icon: "slider.horizontal.3") {
                                customTarget = current
                            }

                            secondaryModeButton(title: "On Me", icon: "gift") {
                                commitSplitMode(current, mode: .treat, direction: .right)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                } else {
                    emptyQueueState(
                        reviewedMonthCount: reviewedMonthCount,
                        reviewedAllCount: reviewedAllCount
                    )
                }
            }
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Swipe to Sort")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if reviewedAllCount > 0 || !skippedIds.isEmpty || olderTotalCount > 0 {
                        Menu {
                            if olderTotalCount > 0 {
                                Button(role: .destructive) {
                                    showDropOlderConfirm = true
                                } label: {
                                    Label("Drop Older Than \(currentMonthStartShort) (\(olderTotalCount))", systemImage: "calendar.badge.minus")
                                }
                                Divider()
                            }
                            if !skippedIds.isEmpty {
                                Button {
                                    skippedIds.removeAll()
                                    DuetHaptics.tap()
                                } label: {
                                    Label("Bring Back Skipped (\(skippedIds.count))", systemImage: "arrow.counterclockwise")
                                }
                            }
                            if reviewedMonthCount > 0 {
                                Button {
                                    pendingRequeueMonthOnly = true
                                    showRequeueConfirm = true
                                } label: {
                                    Label("Re-sort \(model.selectedMonth.shortTitle) (\(reviewedMonthCount))", systemImage: "arrow.uturn.left.circle")
                                }
                            }
                            if reviewedAllCount > 0 {
                                Button {
                                    pendingRequeueMonthOnly = false
                                    showRequeueConfirm = true
                                } label: {
                                    Label("Re-sort All Sorted (\(reviewedAllCount))", systemImage: "rectangle.stack.badge.plus")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                    }
                }
            }
            .confirmationDialog(
                "Drop transactions before \(currentMonthStartShort)?",
                isPresented: $showDropOlderConfirm,
                titleVisibility: .visible
            ) {
                Button("Drop \(olderTotalCount) & Start From \(currentMonthStartShort)", role: .destructive) {
                    skippedIds.removeAll()
                    undoStack.removeAll()
                    _ = model.setTrackingStartDate(currentMonthStart, pruneOlderTransactions: true)
                    DuetHaptics.medium()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Removes \(olderTotalCount) transaction\(olderTotalCount == 1 ? "" : "s") before \(currentMonthStart.formatted(date: .abbreviated, time: .omitted)) and skips older bank imports going forward. Account balances stay intact, and you can adjust this date anytime in Settings.")
            }
            .confirmationDialog(
                pendingRequeueMonthOnly
                    ? "Put \(model.selectedMonth.shortTitle) expenses back in the queue?"
                    : "Put all sorted expenses back in the queue?",
                isPresented: $showRequeueConfirm,
                titleVisibility: .visible
            ) {
                let targetMonth: MonthKey? = pendingRequeueMonthOnly ? model.selectedMonth : nil
                let count = model.reviewedSortableExpensesCount(in: targetMonth)
                Button("Move \(count) Back to Queue", role: .destructive) {
                    skippedIds.removeAll()
                    undoStack.removeAll()
                    _ = model.requeueReviewedExpenses(in: targetMonth)
                    DuetHaptics.medium()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This resets those expenses to unsorted so you can swipe through them again. Transfers, card payments, investments, and income are untouched.")
            }
            .sheet(item: $customTarget) { target in
                CustomSortSheet(transaction: target) { updated in
                    undoStack.append(.restoredTransaction(target))
                    model.updateTransaction(updated)
                    DuetHaptics.success()
                }
                .environment(model)
            }
        }
    }

    // MARK: - Empty / Completed Queue State

    private func emptyQueueState(reviewedMonthCount: Int, reviewedAllCount: Int) -> some View {
        VStack {
            Spacer()
            VStack(spacing: 14) {
                Image(systemName: skippedInCurrentFilterCount > 0 ? "forward.circle" : "checkmark.circle")
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(skippedInCurrentFilterCount > 0 ? DuetTheme.amber : DuetTheme.mint)

                Text(skippedInCurrentFilterCount > 0 ? "\(skippedInCurrentFilterCount) Skipped Left" : "All Sorted")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(DuetTheme.textPrimary)

                Text(
                    skippedInCurrentFilterCount > 0
                        ? "You skipped \(skippedInCurrentFilterCount) expense\(skippedInCurrentFilterCount == 1 ? "" : "s") in this pass. Review them now or come back later."
                        : (partnerFilter == .ours
                           ? "Every logged expense has been sorted."
                           : "All expenses on \(partnerFilter.displayName(for: model.profile))'s cards are sorted.")
                )
                .font(.subheadline)
                .foregroundStyle(DuetTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)

                VStack(spacing: 10) {
                    if skippedInCurrentFilterCount > 0 {
                        Button("Review Skipped (\(skippedInCurrentFilterCount))") {
                            skippedIds.removeAll()
                            DuetHaptics.tap()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.canvas)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(Color.white))
                    }

                    HStack(spacing: 10) {
                        if !undoStack.isEmpty {
                            Button("Undo Last") {
                                undoLastAction()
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
                        .foregroundStyle(skippedInCurrentFilterCount > 0 ? DuetTheme.textPrimary : DuetTheme.canvas)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(skippedInCurrentFilterCount > 0 ? DuetTheme.surfaceElevated : Color.white))
                    }

                    if reviewedAllCount > 0 {
                        Button {
                            pendingRequeueMonthOnly = reviewedMonthCount > 0
                            showRequeueConfirm = true
                        } label: {
                            Label(
                                reviewedMonthCount > 0
                                    ? "Re-sort \(model.selectedMonth.shortTitle) Expenses (\(reviewedMonthCount))"
                                    : "Re-sort All Past Expenses (\(reviewedAllCount))",
                                systemImage: "arrow.uturn.left.circle"
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                            .padding(.top, 6)
                        }
                    }
                }
                .padding(.top, 6)
            }
            Spacer()
        }
    }

    // MARK: - Swipe Card

    private func swipeCard(for tx: DuetCore.Transaction, isTopCard: Bool) -> some View {
        let cat = model.category(for: tx.categoryId)
        let cardHolder = model.profile.partner(for: tx.paidBy)
        let halfAmount = CurrencyFormatter.roundCents(tx.amount / 2)
        let otherAccent = Color(hex: otherPartner.accentHex)

        let leftIsIOU = tx.paidBy != otherRole
        let rightIsIOU = tx.paidBy != meRole

        let borderColor: Color = {
            guard isTopCard else { return DuetTheme.borderSubtle }
            if upProgress > 0.15 { return DuetTheme.mint.opacity(0.35 + 0.65 * upProgress) }
            if leftProgress > 0.15 { return otherAccent.opacity(0.35 + 0.65 * leftProgress) }
            if rightProgress > 0.15 { return Color.white.opacity(0.3 + 0.7 * rightProgress) }
            return DuetTheme.borderHighlight
        }()

        return ZStack(alignment: .top) {
            VStack(spacing: 16) {
                HStack {
                    PartnerChip(partner: cardHolder, compact: false)
                    Spacer()
                    Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }

                Spacer(minLength: 2)

                CategoryBadge(category: cat, size: 60)

                VStack(spacing: 5) {
                    Text(tx.merchant)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Text(cat.name)
                        .font(.footnote)
                        .foregroundStyle(DuetTheme.textSecondary)
                }

                Text(model.formatCurrency(tx.amount))
                    .font(.system(size: 40, weight: .bold))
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

                Spacer(minLength: 2)

                Divider().overlay(DuetTheme.separator)

                // Compact 3-way legend
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.left")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(otherAccent)
                        Text(otherPartner.name)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(DuetTheme.mint)
                        Text("50/50 (\(model.formatCurrency(halfAmount)))")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Myself")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                            .lineLimit(1)
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.white)
                    }
                }
            }
            .padding(22)

            // 3-way directional stamp overlays
            if isTopCard {
                VStack {
                    HStack {
                        // Swipe Right -> MYSELF stamp (top-left)
                        swipeStamp(
                            title: "MYSELF",
                            subtitle: rightIsIOU ? "100% IOU TO \(cardHolder.name.uppercased())" : nil,
                            tint: Color.white
                        )
                        .rotationEffect(.degrees(-12))
                        .opacity(rightProgress)

                        Spacer()

                        // Swipe Left -> OTHER PARTNER stamp (top-right)
                        swipeStamp(
                            title: otherPartner.name.uppercased(),
                            subtitle: leftIsIOU ? "100% IOU TO \(cardHolder.name.uppercased())" : nil,
                            tint: otherAccent
                        )
                        .rotationEffect(.degrees(12))
                        .opacity(leftProgress)
                    }
                    .padding(.top, 60)
                    .padding(.horizontal, 18)

                    Spacer()

                    // Swipe Up -> 50/50 SPLIT stamp (bottom-center)
                    swipeStamp(
                        title: "50/50 SPLIT",
                        subtitle: "\(model.formatCurrency(halfAmount)) EACH",
                        tint: DuetTheme.mint
                    )
                    .opacity(upProgress)
                    .padding(.bottom, 56)
                }
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 365, maxHeight: 425)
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

    private func swipeStamp(title: String, subtitle: String?, tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .tracking(1.3)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.6)
            }
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(DuetTheme.canvas.opacity(0.88))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(tint, lineWidth: 1.5)
                )
        )
    }

    private func secondaryModeButton(
        title: String,
        icon: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(disabled ? DuetTheme.textMuted : DuetTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(DuetTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75)
                    )
            )
        }
        .disabled(disabled || isAnimatingCardOut)
    }

    // MARK: - Actions

    private func flyOutOffset(for direction: SwipeDirection) -> CGSize {
        switch direction {
        case .left: return CGSize(width: -520, height: 24)
        case .right: return CGSize(width: 520, height: 24)
        case .up: return CGSize(width: 0, height: -620)
        case .skip: return CGSize(width: 0, height: 320)
        }
    }

    private func commitAssignOwner(_ tx: DuetCore.Transaction, ownerRole: PartnerRole, direction: SwipeDirection) {
        guard !isAnimatingCardOut else { return }
        isAnimatingCardOut = true
        undoStack.append(.restoredTransaction(tx))
        DuetHaptics.medium()

        withAnimation(.easeIn(duration: 0.2)) {
            dragOffset = flyOutOffset(for: direction)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.19) {
            model.assignExpenseOwner(transactionId: tx.id, ownerRole: ownerRole)
            dragOffset = .zero
            isAnimatingCardOut = false
        }
    }

    private func commitSplitMode(_ tx: DuetCore.Transaction, mode: SplitMode, direction: SwipeDirection) {
        guard !isAnimatingCardOut else { return }
        isAnimatingCardOut = true
        undoStack.append(.restoredTransaction(tx))
        DuetHaptics.medium()

        withAnimation(.easeIn(duration: 0.2)) {
            dragOffset = flyOutOffset(for: direction)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.19) {
            model.quickUpdateSplit(transactionId: tx.id, mode: mode)
            dragOffset = .zero
            isAnimatingCardOut = false
        }
    }

    private func commitSkip(_ tx: DuetCore.Transaction) {
        guard !isAnimatingCardOut else { return }
        isAnimatingCardOut = true
        undoStack.append(.unskipped(tx.id))
        DuetHaptics.tap()

        withAnimation(.easeIn(duration: 0.18)) {
            dragOffset = flyOutOffset(for: .skip)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) {
            skippedIds.append(tx.id)
            dragOffset = .zero
            isAnimatingCardOut = false
        }
    }

    private func undoLastAction() {
        guard let last = undoStack.popLast() else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            switch last {
            case .restoredTransaction(let previous):
                skippedIds.removeAll { $0 == previous.id }
                model.updateTransaction(previous)
            case .unskipped(let id):
                skippedIds.removeAll { $0 == id }
            }
        }
        DuetHaptics.tap()
    }
}

// MARK: - Custom Sort Sheet (Custom %, Exact $, Itemize, Category & Non-Spending Reclassification)

private struct CustomSortSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let transaction: DuetCore.Transaction
    let onApply: (DuetCore.Transaction) -> Void

    enum CustomMode: String, CaseIterable, Identifiable {
        case customPercent = "Custom %"
        case exactAmounts = "Exact $"
        case treat = "On Me"
        case itemized = "Itemize"
        var id: String { rawValue }
    }

    @State private var mode: CustomMode = .customPercent
    @State private var partnerAPct: Double = 50
    @State private var exactAText: String = ""
    @State private var exactBText: String = ""
    @State private var selectedCategoryId: UUID = DefaultCategories.otherId
    @State private var lineItems: [ReceiptLineItem] = []
    @State private var receiptTax: Decimal = 0
    @State private var receiptTip: Decimal = 0
    @State private var showReceiptEditor = false

    private var draftTransaction: DuetCore.Transaction {
        var copy = transaction
        copy.categoryId = selectedCategoryId
        copy.isReviewed = true
        switch mode {
        case .customPercent:
            copy.split = SplitConfiguration(mode: .customPercentage, partnerAPercentage: partnerAPct)
        case .exactAmounts:
            copy.split = SplitConfiguration(
                mode: .exactAmounts,
                partnerAExactAmount: Decimal(string: exactAText.replacingOccurrences(of: ",", with: "")) ?? 0,
                partnerBExactAmount: Decimal(string: exactBText.replacingOccurrences(of: ",", with: "")) ?? 0
            )
        case .treat:
            copy.split = .treat
        case .itemized:
            copy.split = SplitConfiguration(
                mode: .itemizedReceipt,
                lineItems: lineItems,
                receiptTax: receiptTax,
                receiptTip: receiptTip
            )
        }
        return copy
    }

    private var previewSplit: ComputedSplit {
        SplitEngine.computeSplit(for: draftTransaction, profile: model.profile)
    }

    private var spendingCategories: [FinanceCategory] {
        model.data.categories.filter { !$0.isIncome && $0.group != .transfers }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    // Expense header
                    VStack(spacing: 4) {
                        Text(transaction.merchant)
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text(model.formatCurrency(transaction.amount))
                            .font(.system(size: 30, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(DuetTheme.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .duetCard(padding: 16)

                    // Custom split controls
                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Custom Split")

                        Picker("Mode", selection: $mode) {
                            ForEach(CustomMode.allCases) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: mode) { _, newMode in
                            if newMode == .itemized && lineItems.isEmpty {
                                showReceiptEditor = true
                            }
                        }

                        switch mode {
                        case .customPercent:
                            VStack(spacing: 8) {
                                Slider(value: $partnerAPct, in: 0...100, step: 5)
                                    .tint(Color.white)
                                HStack {
                                    Text("\(model.profile.partnerA.name) \(Int(partnerAPct))%")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color(hex: model.profile.partnerA.accentHex))
                                    Spacer()
                                    Text("\(model.profile.partnerB.name) \(100 - Int(partnerAPct))%")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color(hex: model.profile.partnerB.accentHex))
                                }
                            }

                        case .exactAmounts:
                            HStack(spacing: 10) {
                                DuetCurrencyField(
                                    label: model.profile.partnerA.name,
                                    placeholder: "0.00",
                                    text: $exactAText
                                )
                                DuetCurrencyField(
                                    label: model.profile.partnerB.name,
                                    placeholder: "0.00",
                                    text: $exactBText
                                )
                            }

                        case .treat:
                            Text("Logged as a shared treat by \(model.profile.partner(for: transaction.paidBy).name) with $0 owed back.")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)

                        case .itemized:
                            Button {
                                showReceiptEditor = true
                            } label: {
                                HStack {
                                    Image(systemName: "list.bullet.rectangle")
                                    Text(lineItems.isEmpty
                                         ? "Add receipt line items"
                                         : "\(lineItems.count) items · Tax \(model.formatCurrency(receiptTax)) · Tip \(model.formatCurrency(receiptTip))")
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

                        // Live partner shares preview
                        HStack(spacing: 10) {
                            sharePreviewBox(partner: model.profile.partnerA, amount: previewSplit.partnerAShare)
                            sharePreviewBox(partner: model.profile.partnerB, amount: previewSplit.partnerBShare)
                        }
                    }
                    .duetCard()

                    // Category adjustment
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Category")
                        HStack {
                            Text("Spending Category")
                                .font(.subheadline)
                                .foregroundStyle(DuetTheme.textSecondary)
                            Spacer()
                            Picker("Category", selection: $selectedCategoryId) {
                                ForEach(spendingCategories) { cat in
                                    Text(cat.name).tag(cat.id)
                                }
                            }
                            .tint(DuetTheme.textPrimary)
                        }
                    }
                    .duetCard()

                    // Quick non-spending reclassification (for oddball transfers/investments/card payments)
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Not Monthly Spending?")
                        Text("Exclude from budgets, spending totals, and splits:")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textSecondary)

                        HStack(spacing: 8) {
                            nonSpendingButton(title: "Transfer", icon: "arrow.left.arrow.right", categoryId: DefaultCategories.transferId)
                            nonSpendingButton(title: "Card Pmt", icon: "creditcard.fill", categoryId: DefaultCategories.creditCardPaymentId)
                            nonSpendingButton(title: "Investment", icon: "chart.line.uptrend.xyaxis", categoryId: DefaultCategories.investmentsId)
                        }
                    }
                    .duetCard()

                    Button {
                        onApply(draftTransaction)
                        dismiss()
                    } label: {
                        Text("Apply & Next")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                    }
                    .disabled(mode == .itemized && lineItems.isEmpty)
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Custom Sort")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                selectedCategoryId = transaction.categoryId
                partnerAPct = transaction.split.partnerAPercentage
                let half = CurrencyFormatter.roundCents(transaction.amount / 2)
                let rem = CurrencyFormatter.roundCents(transaction.amount - half)
                exactAText = "\(half)"
                exactBText = "\(rem)"
                lineItems = transaction.split.lineItems
                receiptTax = transaction.split.receiptTax
                receiptTip = transaction.split.receiptTip
            }
            .sheet(isPresented: $showReceiptEditor) {
                ItemizedReceiptSheet(
                    profile: model.profile,
                    lineItems: $lineItems,
                    tax: $receiptTax,
                    tip: $receiptTip,
                    onApplyTotal: { _ in
                        mode = .itemized
                    }
                )
            }
        }
    }

    private func sharePreviewBox(partner: Partner, amount: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(partner.name)'s share")
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
            Text(model.formatCurrency(amount))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color(hex: partner.accentHex))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
    }

    private func nonSpendingButton(title: String, icon: String, categoryId: UUID) -> some View {
        Button {
            var updated = transaction
            updated.kind = .transfer
            updated.categoryId = categoryId
            updated.split = .personal
            updated.isReviewed = true
            onApply(updated)
            dismiss()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(DuetTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(DuetTheme.surfaceElevated)
            )
        }
    }
}
