import SwiftUI
import DuetCore

/// Editorial 5-slide monthly couple review ("Money Date") inspired by Apple Card & Opal.
struct MoneyDateView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var currentSlide = 0
    private let slideCount = 5

    private var report: MoneyDateReport {
        model.moneyDateReport
    }

    var body: some View {
        ZStack {
            slideBackground(for: currentSlide)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.35), value: currentSlide)

            VStack(spacing: 16) {
                // Segmented progress indicator
                HStack(spacing: 5) {
                    ForEach(0..<slideCount, id: \.self) { idx in
                        Capsule()
                            .fill(idx <= currentSlide ? Color.white : Color.white.opacity(0.18))
                            .frame(height: 2.5)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)

                HStack {
                    Text("MONEY DATE · \(report.month.displayTitle.uppercased())")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(1.0)
                        .foregroundStyle(DuetTheme.textSecondary)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color.white.opacity(0.1)))
                    }
                }
                .padding(.horizontal, 18)

                TabView(selection: $currentSlide) {
                    slideOneSyncScore.tag(0)
                    slideTwoNetWorthAndCashflow.tag(1)
                    slideThreeSharedSpending.tag(2)
                    slideFourHighlights.tag(3)
                    slideFiveConversationPrompt.tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                HStack {
                    if currentSlide > 0 {
                        Button("Back") {
                            withAnimation { currentSlide -= 1 }
                            DuetHaptics.tap()
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textSecondary)
                    } else {
                        Spacer().frame(width: 44)
                    }

                    Spacer()

                    Button {
                        DuetHaptics.medium()
                        if currentSlide < slideCount - 1 {
                            withAnimation { currentSlide += 1 }
                        } else {
                            dismiss()
                        }
                    } label: {
                        Text(currentSlide < slideCount - 1 ? "Next" : "Done")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .padding(.horizontal, 26)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.white))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
    }

    private func slideBackground(for idx: Int) -> LinearGradient {
        switch idx {
        case 0:
            return LinearGradient(colors: [Color(hex: "#0D0F14"), Color(hex: "#09090B")], startPoint: .top, endPoint: .bottom)
        case 1:
            return LinearGradient(colors: [Color(hex: "#0B1412"), Color(hex: "#09090B")], startPoint: .top, endPoint: .bottom)
        case 2:
            return LinearGradient(colors: [Color(hex: "#141018"), Color(hex: "#09090B")], startPoint: .top, endPoint: .bottom)
        case 3:
            return LinearGradient(colors: [Color(hex: "#0E131A"), Color(hex: "#09090B")], startPoint: .top, endPoint: .bottom)
        default:
            return LinearGradient(colors: [Color(hex: "#121216"), Color(hex: "#09090B")], startPoint: .top, endPoint: .bottom)
        }
    }

    // MARK: - Slide 1: Sync Score

    private var slideOneSyncScore: some View {
        VStack(spacing: 24) {
            Spacer()

            HStack(spacing: -8) {
                PartnerAvatar(partner: model.profile.partnerA, size: 42)
                PartnerAvatar(partner: model.profile.partnerB, size: 42)
            }

            ZStack {
                ProgressRingView(
                    progress: Double(report.vibeScore) / 100.0,
                    color: DuetTheme.mint,
                    lineWidth: 10,
                    size: 164
                )
                VStack(spacing: 2) {
                    Text("\(report.vibeScore)")
                        .font(.system(size: 52, weight: .bold))
                        .tracking(-1)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    SectionLabel("Sync Score")
                }
            }

            VStack(spacing: 8) {
                Text(report.vibeTitle)
                    .font(.title.weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text(report.vibeSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
            }
            Spacer()
        }
    }

    // MARK: - Slide 2: Net Worth & Cashflow

    private var slideTwoNetWorthAndCashflow: some View {
        VStack(spacing: 20) {
            Spacer()
            SectionLabel("Net Worth & Cashflow")

            Text(model.formatWhole(report.netWorthEnd))
                .font(.system(size: 46, weight: .bold))
                .tracking(-1)
                .monospacedDigit()
                .foregroundStyle(.white)

            Text("\(model.formatWhole(report.netWorthDelta, showSign: true)) this month")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(report.netWorthDelta >= 0 ? DuetTheme.mint : DuetTheme.coral)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill((report.netWorthDelta >= 0 ? DuetTheme.mint : DuetTheme.coral).opacity(0.14)))

            HStack(spacing: 10) {
                metricBox(title: "Saved", value: model.formatWhole(report.netSaved), accent: DuetTheme.mint)
                metricBox(title: "Savings Rate", value: CurrencyFormatter.formatPercent(report.savingsRatePercent, decimals: 0), accent: DuetTheme.textPrimary)
                metricBox(title: "No-Spend Days", value: "\(report.noSpendDays)", accent: DuetTheme.textPrimary)
            }
            .padding(.horizontal, 20)
            Spacer()
        }
    }

    // MARK: - Slide 3: Shared Spending

    private var slideThreeSharedSpending: some View {
        VStack(spacing: 20) {
            Spacer()
            SectionLabel("Shared Spending")

            Text(model.formatWhole(report.sharedSpendTotal))
                .font(.system(size: 44, weight: .bold))
                .tracking(-0.8)
                .monospacedDigit()
                .foregroundStyle(.white)
            Text("across shared expenses in \(report.month.shortTitle)")
                .font(.subheadline)
                .foregroundStyle(DuetTheme.textSecondary)

            if let topCat = report.topCategory {
                HStack(spacing: 12) {
                    CategoryBadge(category: topCat, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Top Category")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                        Text(topCat.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text(model.formatCurrency(report.topCategoryAmount))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .duetCard(padding: 14)
                .padding(.horizontal, 20)
            }

            if let splurge = report.biggestSplurge {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Largest Discretionary Expense")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                        Text(splurge.merchant)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text(model.formatCurrency(splurge.amount))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                .duetCard(padding: 14)
                .padding(.horizontal, 20)
            }
            Spacer()
        }
    }

    // MARK: - Slide 4: Highlights

    private var slideFourHighlights: some View {
        VStack(spacing: 16) {
            Spacer()
            SectionLabel("Monthly Highlights")

            VStack(spacing: 10) {
                ForEach(report.insights.prefix(4)) { insight in
                    HStack(spacing: 12) {
                        SymbolBadge(
                            systemName: insight.iconName,
                            tint: toneColor(insight.tone),
                            size: 36
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(insight.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text(insight.detail)
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                        Spacer()
                    }
                    .duetCard(padding: 14)
                }
            }
            .padding(.horizontal, 20)
            Spacer()
        }
    }

    // MARK: - Slide 5: Conversation Prompt

    private var slideFiveConversationPrompt: some View {
        VStack(spacing: 20) {
            Spacer()
            SymbolBadge(systemName: "bubble.left.and.bubble.right", tint: DuetTheme.textPrimary, size: 52)
            SectionLabel("Check-In Question")

            Text("\"\(report.suggestedMoneyDatePrompt)\"")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Text("Take five minutes together to align on priorities for next month.")
                .font(.subheadline)
                .foregroundStyle(DuetTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
            Spacer()
        }
    }

    private func toneColor(_ tone: MoneyInsight.Tone) -> Color {
        switch tone {
        case .positive: return DuetTheme.mint
        case .neutral: return DuetTheme.cyan
        case .caution: return DuetTheme.amber
        }
    }

    private func metricBox(title: String, value: String, accent: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
            Text(value)
                .font(.headline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(DuetTheme.surface)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
        )
    }
}
