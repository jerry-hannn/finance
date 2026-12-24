import SwiftUI
import Charts
import DuetCore

struct DashboardView: View {
    @Environment(DuetAppModel.self) private var model
    let onOpenAddExpense: () -> Void
    let onOpenMoneyDate: () -> Void
    let onOpenSettings: () -> Void
    let onJumpToTab: (DuetTab) -> Void

    @State private var showReviewQueue = false
    @State private var showSettleUp = false
    @State private var showBudgetSetup = false

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    headerSection

                    LensSwitcherPill(
                        lens: Binding(
                            get: { model.activeLens },
                            set: { model.activeLens = $0 }
                        ),
                        profile: model.profile
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 2)

                    statusStripCard

                    spendingPaceCard

                    netWorthCard

                    monthlyReviewCard

                    upcomingPreviewCard

                    goalsPreviewCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .sheet(isPresented: $showReviewQueue) {
            ReviewQueueView()
                .environment(model)
        }
        .sheet(isPresented: $showSettleUp) {
            SettleUpSheet()
                .environment(model)
        }
        .sheet(isPresented: $showBudgetSetup) {
            BulkBudgetEditorSheet()
                .environment(model)
        }
    }

    // MARK: - Editorial Header

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.profile.householdName)
                    .font(.system(size: 24, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(DuetTheme.textPrimary)
                Text(model.selectedMonth.displayTitle)
                    .font(.footnote)
                    .foregroundStyle(DuetTheme.textMuted)
            }

            Spacer()

            HStack(spacing: 8) {
                Button {
                    DuetHaptics.tap()
                    onOpenSettings()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(DuetTheme.surface))
                        .overlay(Circle().strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                }

                Button {
                    DuetHaptics.medium()
                    onOpenAddExpense()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DuetTheme.canvas)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color.white))
                }
            }
        }
    }

    // MARK: - Compact Status Card (Settle-Up + Review Inbox unified)

    private var statusStripCard: some View {
        let summary = model.balanceSummary
        let unreviewed = model.unreviewedTransactions.count

        return VStack(spacing: 0) {
            // Settle-up row
            HStack(spacing: 12) {
                SymbolBadge(
                    systemName: summary.isAllSquare ? "checkmark" : "arrow.left.arrow.right",
                    tint: summary.isAllSquare ? DuetTheme.mint : DuetTheme.lilac,
                    size: 36
                )

                VStack(alignment: .leading, spacing: 2) {
                    if summary.isAllSquare {
                        Text("All settled")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("No open balance between you")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    } else if let debtor = summary.debtor, let creditor = summary.creditor {
                        let debtorName = model.profile.partner(for: debtor).name
                        let creditorName = model.profile.partner(for: creditor).name
                        Text("\(debtorName) owes \(creditorName) \(model.formatCurrency(summary.amountOwed))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("\(summary.unsettledTransactionCount) shared expenses")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                }

                Spacer()

                Button {
                    DuetHaptics.tap()
                    if summary.isAllSquare {
                        onJumpToTab(.split)
                    } else {
                        showSettleUp = true
                    }
                } label: {
                    Text(summary.isAllSquare ? "Details" : "Settle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(summary.isAllSquare ? DuetTheme.textPrimary : DuetTheme.canvas)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(summary.isAllSquare ? DuetTheme.surfaceElevated : Color.white))
                }
            }
            .padding(14)
            .contentShape(Rectangle())
            .onTapGesture { onJumpToTab(.split) }

            if unreviewed > 0 {
                Divider().overlay(DuetTheme.separator).padding(.horizontal, 14)

                Button {
                    DuetHaptics.medium()
                    showReviewQueue = true
                } label: {
                    HStack(spacing: 12) {
                        SymbolBadge(systemName: "rectangle.stack", tint: DuetTheme.amber, size: 36)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(unreviewed) unsorted expense\(unreviewed == 1 ? "" : "s")")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("Swipe to categorize and split")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                        }

                        Spacer()

                        Text("Sort")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.white))
                    }
                    .padding(14)
                }
                .buttonStyle(.plain)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                .fill(DuetTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                        .strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75)
                )
        )
    }

    // MARK: - Spending Pace Card

    private var spendingPaceCard: some View {
        let overview = model.budgetOverview
        let delta = overview.paceDeltaAmount
        let isUnderPace = delta <= 0

        return VStack(alignment: .leading, spacing: 14) {
            if overview.totalEffectiveBudget <= 0 {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel("Spending Pace")
                        Text(model.formatWhole(overview.totalSpent))
                            .font(.system(size: 30, weight: .semibold))
                            .tracking(-0.6)
                            .monospacedDigit()
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("Spent this month · no budget target set")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    Spacer()
                    Button {
                        showBudgetSetup = true
                        DuetHaptics.tap()
                    } label: {
                        Text("Set Budget")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color.white))
                    }
                }
            } else {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel("Spending Pace")

                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(model.formatWhole(overview.totalSpent))
                                .font(.system(size: 30, weight: .semibold))
                                .tracking(-0.6)
                                .monospacedDigit()
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("of \(model.formatWhole(overview.totalEffectiveBudget))")
                                .font(.subheadline)
                                .foregroundStyle(DuetTheme.textMuted)
                        }
                    }

                    Spacer()

                    Text(isUnderPace
                         ? "\(model.formatWhole(abs(delta))) under"
                         : "\(model.formatWhole(delta)) over")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isUnderPace ? DuetTheme.mint : DuetTheme.coral)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill((isUnderPace ? DuetTheme.mint : DuetTheme.coral).opacity(0.12))
                        )
                }

                SpendingPaceChartView(
                    points: model.spendingPaceSeries,
                    status: overview.overallStatus,
                    currencyCode: model.profile.currencyCode
                )

                HStack(spacing: 14) {
                    legendItem(color: DuetTheme.mint, label: "Actual")
                    legendItem(color: Color.white.opacity(0.35), label: "Ideal")
                    legendItem(color: Color.white.opacity(0.18), label: "Last month")
                    Spacer()
                    Button {
                        showBudgetSetup = true
                        DuetHaptics.tap()
                    } label: {
                        Text("Edit")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(DuetTheme.surfaceElevated))
                    }
                    Button {
                        onJumpToTab(.plan)
                    } label: {
                        HStack(spacing: 3) {
                            Text("Budgets")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DuetTheme.textSecondary)
                    }
                }
            }
        }
        .duetCard()
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
        }
    }

    // MARK: - Net Worth Card

    private var netWorthCard: some View {
        let nw = model.netWorthSnapshot
        let timeline = model.netWorthTimeline
        let firstVal = timeline.first?.netWorth ?? nw.netWorth
        let change = nw.netWorth - firstVal

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel("Net Worth · \(model.activeLens.displayName(for: model.profile))")
                    Text(model.formatWhole(nw.netWorth))
                        .font(.system(size: 30, weight: .semibold))
                        .tracking(-0.6)
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(model.formatWhole(change, showSign: true))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(change >= 0 ? DuetTheme.mint : DuetTheme.coral)
                    Text("6 months")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textMuted)
                }
            }

            Chart(timeline) { point in
                AreaMark(
                    x: .value("Month", point.date),
                    y: .value("Net Worth", NSDecimalNumber(decimal: point.netWorth).doubleValue)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.white.opacity(0.14), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("Month", point.date),
                    y: .value("Net Worth", NSDecimalNumber(decimal: point.netWorth).doubleValue)
                )
                .foregroundStyle(Color.white.opacity(0.9))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 64)

            HStack(spacing: 0) {
                metricColumn(label: "Assets", value: model.formatWhole(nw.totalAssets), color: DuetTheme.textPrimary)
                Divider().frame(height: 26).overlay(DuetTheme.separator)
                metricColumn(label: "Debt", value: model.formatWhole(nw.totalLiabilities), color: DuetTheme.coral)
                Divider().frame(height: 26).overlay(DuetTheme.separator)
                metricColumn(label: "Invested", value: model.formatWhole(nw.totalInvestments), color: DuetTheme.textPrimary)
            }
            .padding(.top, 2)
        }
        .duetCard()
        .onTapGesture { onJumpToTab(.accounts) }
    }

    private func metricColumn(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    // MARK: - Monthly Review (Money Date) Card

    private var monthlyReviewCard: some View {
        let report = model.moneyDateReport
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    ProgressRingView(
                        progress: Double(report.vibeScore) / 100.0,
                        color: DuetTheme.mint,
                        lineWidth: 5,
                        size: 54
                    )
                    Text("\(report.vibeScore)")
                        .font(.system(size: 16, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    SectionLabel("Monthly Money Date")
                    Text(report.vibeTitle)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text(report.vibeSubtitle)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button {
                DuetHaptics.medium()
                onOpenMoneyDate()
            } label: {
                HStack {
                    Text("Open \(report.month.shortTitle) Recap")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(DuetTheme.canvas)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
            }
        }
        .duetCard()
    }

    // MARK: - Upcoming Bills Preview

    private var upcomingPreviewCard: some View {
        let upcoming = Array(model.recurringSummary.upcomingWithin30Days.prefix(3))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel("Upcoming Bills")
                Spacer()
                Button("See all") { onJumpToTab(.plan) }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            if upcoming.isEmpty {
                Text("No upcoming bills in the next 30 days.")
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
            } else {
                ForEach(Array(upcoming.enumerated()), id: \.element.id) { idx, item in
                    if idx > 0 {
                        Divider().overlay(DuetTheme.separator)
                    }
                    HStack(spacing: 12) {
                        SymbolBadge(systemName: item.iconName, tint: DuetTheme.textSecondary, size: 34)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("Due \(item.nextDueDate.formatted(.dateTime.month(.abbreviated).day()))")
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textMuted)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 3) {
                            Text(model.formatCurrency(item.amount))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(DuetTheme.textPrimary)
                            SplitModeBadge(mode: item.split.mode)
                        }
                    }
                }
            }
        }
        .duetCard()
    }

    // MARK: - Shared Goals Preview

    private var goalsPreviewCard: some View {
        let previewGoals = Array(model.data.goals.prefix(2))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel("Shared Goals")
                Spacer()
                Button("Manage") { onJumpToTab(.plan) }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            ForEach(Array(previewGoals.enumerated()), id: \.element.id) { idx, goal in
                if idx > 0 {
                    Divider().overlay(DuetTheme.separator)
                }
                HStack(spacing: 12) {
                    ZStack {
                        ProgressRingView(
                            progress: goal.progressRatio,
                            color: Color(hex: goal.colorHex),
                            lineWidth: 4,
                            size: 40
                        )
                        Image(systemName: goal.iconName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color(hex: goal.colorHex))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(goal.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("\(model.formatWhole(goal.currentAmount)) of \(model.formatWhole(goal.targetAmount))")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }

                    Spacer()

                    Text("\(Int(goal.progressRatio * 100))%")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textSecondary)
                }
            }
        }
        .duetCard()
    }
}
