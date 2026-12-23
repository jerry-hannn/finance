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

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    headerSection

                    LensSwitcherPill(
                        lens: Binding(
                            get: { model.activeLens },
                            set: { model.activeLens = $0 }
                        ),
                        profile: model.profile
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)

                    settleUpBannerCard

                    if !model.unreviewedTransactions.isEmpty {
                        reviewQueueBanner
                    }

                    spendingPaceCard

                    netWorthPulseCard

                    vibeAndMoneyDateCard

                    upcomingPreviewCard

                    goalsPreviewCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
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
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("duet")
                        .font(.system(size: 28, weight: .black, design: .rounded))
                        .foregroundStyle(DuetTheme.duetGradient)
                    Text("•")
                        .foregroundStyle(DuetTheme.textMuted)
                    Text(model.profile.householdName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                Text(model.selectedMonth.displayTitle)
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textMuted)
            }

            Spacer()

            HStack(spacing: 10) {
                Button {
                    DuetHaptics.tap()
                    onOpenSettings()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(DuetTheme.surfaceElevated))
                }

                Button {
                    DuetHaptics.medium()
                    onOpenAddExpense()
                } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DuetTheme.canvas)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(DuetTheme.mint))
                }
            }
        }
    }

    // MARK: - Live Settle-Up Banner

    private var settleUpBannerCard: some View {
        let summary = model.balanceSummary
        return HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(summary.isAllSquare ? DuetTheme.mint.opacity(0.18) : DuetTheme.lilac.opacity(0.18))
                    .frame(width: 44, height: 44)
                Text(summary.isAllSquare ? "✨" : "💸")
                    .font(.title3)
            }

            VStack(alignment: .leading, spacing: 3) {
                if summary.isAllSquare {
                    Text("You two are all square")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Zero balance owed • \(summary.treatCountPartnerA + summary.treatCountPartnerB) treats logged")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                } else if let debtor = summary.debtor, let creditor = summary.creditor {
                    let debtorName = model.profile.partner(for: debtor).name
                    let creditorName = model.profile.partner(for: creditor).name
                    Text("\(debtorName) owes \(creditorName) \(model.formatCurrency(summary.amountOwed))")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("\(summary.unsettledTransactionCount) shared expenses • Tap to settle")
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
                Text(summary.isAllSquare ? "Split" : "Settle")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DuetTheme.canvas)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(summary.isAllSquare ? DuetTheme.mint : DuetTheme.lilac))
            }
        }
        .duetCard(glow: summary.isAllSquare ? DuetTheme.mint : DuetTheme.lilac, padding: 14)
        .onTapGesture { onJumpToTab(.split) }
    }

    // MARK: - Copilot-Style Review Inbox Banner

    private var reviewQueueBanner: some View {
        Button {
            DuetHaptics.medium()
            showReviewQueue = true
        } label: {
            HStack(spacing: 12) {
                Text("⚡️")
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(model.unreviewedTransactions.count) expenses waiting for review")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Swipe to confirm categories & splits in 10 seconds")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DuetTheme.amber)
            }
            .duetCard(glow: DuetTheme.amber, padding: 14)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Copilot-Style Spending Pace Card

    private var spendingPaceCard: some View {
        let overview = model.budgetOverview
        let delta = overview.paceDeltaAmount
        let isUnderPace = delta <= 0

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SPENDING PACE")
                        .font(.caption2.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(DuetTheme.textMuted)

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(model.formatWhole(overview.totalSpent))
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("of \(model.formatWhole(overview.totalEffectiveBudget))")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                }

                Spacer()

                Text(isUnderPace
                     ? "\(model.formatWhole(abs(delta))) under pace"
                     : "\(model.formatWhole(delta)) over pace")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isUnderPace ? DuetTheme.mint : DuetTheme.coral)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill((isUnderPace ? DuetTheme.mint : DuetTheme.coral).opacity(0.15))
                    )
            }

            SpendingPaceChartView(
                points: model.spendingPaceSeries,
                status: overview.overallStatus,
                currencyCode: model.profile.currencyCode
            )

            HStack(spacing: 14) {
                legendDot(color: DuetTheme.mint, label: "Actual")
                legendDot(color: DuetTheme.cyan, label: "Ideal Pace")
                legendDot(color: Color.white.opacity(0.3), label: "Last Month")
                Spacer()
                Button("Budgets →") {
                    onJumpToTab(.plan)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(DuetTheme.mint)
            }
        }
        .duetCard()
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
        }
    }

    // MARK: - Net Worth Pulse Card

    private var netWorthPulseCard: some View {
        let nw = model.netWorthSnapshot
        let timeline = model.netWorthTimeline
        let firstVal = timeline.first?.netWorth ?? nw.netWorth
        let change = nw.netWorth - firstVal

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NET WORTH (\(model.activeLens.displayName(for: model.profile).uppercased()))")
                        .font(.caption2.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(DuetTheme.textMuted)
                    Text(model.formatWhole(nw.netWorth))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(model.formatWhole(change, showSign: true))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(change >= 0 ? DuetTheme.mint : DuetTheme.coral)
                    Text("6M trend")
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
                        colors: [DuetTheme.cyan.opacity(0.28), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("Month", point.date),
                    y: .value("Net Worth", NSDecimalNumber(decimal: point.netWorth).doubleValue)
                )
                .foregroundStyle(DuetTheme.partnerGradient)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 70)

            HStack(spacing: 12) {
                miniStatPill(label: "Assets", value: model.formatWhole(nw.totalAssets), color: DuetTheme.mint)
                miniStatPill(label: "Debt", value: model.formatWhole(nw.totalLiabilities), color: DuetTheme.coral)
                miniStatPill(label: "Invested", value: model.formatWhole(nw.totalInvestments), color: DuetTheme.lilac)
            }
        }
        .duetCard()
        .onTapGesture { onJumpToTab(.accounts) }
    }

    private func miniStatPill(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
            Text(value)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DuetTheme.surfaceElevated))
    }

    // MARK: - Couple Vibe Score & Money Date Card

    private var vibeAndMoneyDateCard: some View {
        let report = model.moneyDateReport
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                ZStack {
                    ProgressRingView(
                        progress: Double(report.vibeScore) / 100.0,
                        color: DuetTheme.mint,
                        lineWidth: 7,
                        size: 66
                    )
                    VStack(spacing: 0) {
                        Text("\(report.vibeScore)")
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("VIBE")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(DuetTheme.mint)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(report.vibeTitle)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text(report.vibeSubtitle)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let topInsight = report.insights.first {
                HStack(spacing: 10) {
                    Text(topInsight.emoji)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(topInsight.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text(topInsight.detail)
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    Spacer()
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
            }

            Button {
                DuetHaptics.medium()
                onOpenMoneyDate()
            } label: {
                HStack {
                    Text("✨ Start Monthly Money Date")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    Image(systemName: "arrow.up.right.circle.fill")
                        .font(.title3)
                }
                .foregroundStyle(DuetTheme.canvas)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DuetTheme.duetGradient))
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                .fill(DuetTheme.moneyDateGradient)
                .overlay(
                    RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                        .strokeBorder(DuetTheme.lilac.opacity(0.35), lineWidth: 1)
                )
        )
    }

    // MARK: - Upcoming Bills Preview

    private var upcomingPreviewCard: some View {
        let upcoming = Array(model.recurringSummary.upcomingWithin30Days.prefix(3))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("UPCOMING BILLS")
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(DuetTheme.textMuted)
                Spacer()
                Button("See all →") { onJumpToTab(.plan) }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DuetTheme.mint)
            }

            if upcoming.isEmpty {
                Text("No upcoming bills in the next 30 days 🎉")
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
            } else {
                ForEach(upcoming) { item in
                    HStack(spacing: 12) {
                        Text(item.emoji)
                            .font(.title3)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(DuetTheme.surfaceElevated))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("Due \(item.nextDueDate.formatted(.dateTime.month(.abbreviated).day()))")
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textSecondary)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 3) {
                            Text(model.formatCurrency(item.amount))
                                .font(.subheadline.weight(.bold))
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
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("SHARED GOALS")
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(DuetTheme.textMuted)
                Spacer()
                Button("Manage →") { onJumpToTab(.plan) }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DuetTheme.mint)
            }

            ForEach(model.data.goals.prefix(2)) { goal in
                HStack(spacing: 12) {
                    ZStack {
                        ProgressRingView(
                            progress: goal.progressRatio,
                            color: Color(hex: goal.colorHex),
                            lineWidth: 5,
                            size: 46
                        )
                        Text(goal.emoji).font(.body)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(goal.name)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("\(model.formatWhole(goal.currentAmount)) of \(model.formatWhole(goal.targetAmount))")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }

                    Spacer()

                    Text("\(Int(goal.progressRatio * 100))%")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Color(hex: goal.colorHex))
                }
            }
        }
        .duetCard()
    }
}
