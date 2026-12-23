import SwiftUI
import DuetCore

/// Interactive 5-slide "Spotify Wrapped meets Monthly Finance Review" Money Date experience for couples.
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
                .animation(.easeInOut(duration: 0.45), value: currentSlide)

            VStack(spacing: 16) {
                // Instagram/Spotify story progress bars
                HStack(spacing: 6) {
                    ForEach(0..<slideCount, id: \.self) { idx in
                        Capsule()
                            .fill(idx <= currentSlide ? Color.white : Color.white.opacity(0.25))
                            .frame(height: 3.5)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                HStack {
                    Text("✨ MONEY DATE • \(report.month.displayTitle.uppercased())")
                        .font(.caption.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(Color.white.opacity(0.8))
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color.white.opacity(0.75))
                    }
                }
                .padding(.horizontal, 16)

                TabView(selection: $currentSlide) {
                    slideOneVibeScore.tag(0)
                    slideTwoCashflowGlowUp.tag(1)
                    slideThreeSharedMoments.tag(2)
                    slideFourSettleUpAndInsights.tag(3)
                    slideFivePromptAndGoals.tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                // Bottom navigation bar
                HStack {
                    if currentSlide > 0 {
                        Button("Back") {
                            withAnimation { currentSlide -= 1 }
                            DuetHaptics.tap()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.8))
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
                        Text(currentSlide < slideCount - 1 ? "Next →" : "Finish Money Date ✨")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(DuetTheme.canvas)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 13)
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
            return LinearGradient(colors: [Color(hex: "#0F172A"), Color(hex: "#311647"), Color(hex: "#0D2B2A")], startPoint: .topLeading, endPoint: .bottomTrailing)
        case 1:
            return LinearGradient(colors: [Color(hex: "#0A1F21"), Color(hex: "#123836"), Color(hex: "#10172A")], startPoint: .topLeading, endPoint: .bottomTrailing)
        case 2:
            return LinearGradient(colors: [Color(hex: "#2D1225"), Color(hex: "#3B1739"), Color(hex: "#131620")], startPoint: .topLeading, endPoint: .bottomTrailing)
        case 3:
            return LinearGradient(colors: [Color(hex: "#131C3A"), Color(hex: "#1E1B4B"), Color(hex: "#0F172A")], startPoint: .topLeading, endPoint: .bottomTrailing)
        default:
            return LinearGradient(colors: [Color(hex: "#0B2428"), Color(hex: "#241942"), Color(hex: "#090B10")], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    // MARK: - Slide 1: Couple Vibe Score

    private var slideOneVibeScore: some View {
        VStack(spacing: 22) {
            Spacer()
            Text("\(model.profile.partnerA.emoji)  +  \(model.profile.partnerB.emoji)")
                .font(.system(size: 46))

            ZStack {
                ProgressRingView(
                    progress: Double(report.vibeScore) / 100.0,
                    color: DuetTheme.mint,
                    lineWidth: 14,
                    size: 168
                )
                VStack(spacing: 2) {
                    Text("\(report.vibeScore)")
                        .font(.system(size: 56, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                    Text("VIBE SCORE")
                        .font(.caption2.weight(.bold))
                        .tracking(1.3)
                        .foregroundStyle(DuetTheme.mint)
                }
            }

            VStack(spacing: 8) {
                Text(report.vibeTitle)
                    .font(.title.weight(.black))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text(report.vibeSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
            Spacer()
        }
    }

    // MARK: - Slide 2: Cashflow & Net Worth Glow-Up

    private var slideTwoCashflowGlowUp: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("NET WORTH & CASHFLOW")
                .font(.caption.weight(.bold))
                .tracking(1.3)
                .foregroundStyle(DuetTheme.mint)

            Text(model.formatWhole(report.netWorthEnd))
                .font(.system(size: 48, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)

            Text("\(model.formatWhole(report.netWorthDelta, showSign: true)) this month 📈")
                .font(.headline.weight(.bold))
                .foregroundStyle(report.netWorthDelta >= 0 ? DuetTheme.mint : DuetTheme.coral)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.12)))

            HStack(spacing: 12) {
                wrappedMetricBox(title: "Saved", value: model.formatWhole(report.netSaved), accent: DuetTheme.mint)
                wrappedMetricBox(title: "Savings Rate", value: CurrencyFormatter.formatPercent(report.savingsRatePercent, decimals: 0), accent: DuetTheme.cyan)
                wrappedMetricBox(title: "No-Spend Days", value: "\(report.noSpendDays) 🔥", accent: DuetTheme.amber)
            }
            .padding(.horizontal, 20)
            Spacer()
        }
    }

    // MARK: - Slide 3: Shared Moments & Top Splurge

    private var slideThreeSharedMoments: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("YOUR SHARED ERA")
                .font(.caption.weight(.bold))
                .tracking(1.3)
                .foregroundStyle(DuetTheme.coral)

            Text(model.formatWhole(report.sharedSpendTotal))
                .font(.system(size: 46, weight: .black, design: .rounded))
                .foregroundStyle(.white)
            Text("spent on life together this month")
                .font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.8))

            if let topCat = report.topCategory {
                VStack(spacing: 6) {
                    Text("\(topCat.emoji) Top Category: \(topCat.name)")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    Text(model.formatCurrency(report.topCategoryAmount))
                        .font(.title3.weight(.black))
                        .foregroundStyle(DuetTheme.amber)
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 20).fill(Color.white.opacity(0.09)))
                .padding(.horizontal, 24)
            }

            if let splurge = report.biggestSplurge {
                VStack(spacing: 4) {
                    Text("✨ Biggest Fun Splurge")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DuetTheme.coral)
                    Text("\(splurge.merchant) — \(model.formatCurrency(splurge.amount))")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.08)))
                .padding(.horizontal, 24)
            }
            Spacer()
        }
    }

    // MARK: - Slide 4: Insights & Tab Check

    private var slideFourSettleUpAndInsights: some View {
        VStack(spacing: 16) {
            Spacer()
            Text("HIGHLIGHTS & INSIGHTS")
                .font(.caption.weight(.bold))
                .tracking(1.3)
                .foregroundStyle(DuetTheme.cyan)

            VStack(spacing: 10) {
                ForEach(report.insights.prefix(4)) { insight in
                    HStack(spacing: 12) {
                        Text(insight.emoji).font(.title2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(insight.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                            Text(insight.detail)
                                .font(.caption)
                                .foregroundStyle(Color.white.opacity(0.78))
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.09)))
                }
            }
            .padding(.horizontal, 20)
            Spacer()
        }
    }

    // MARK: - Slide 5: Money Date Conversation Prompt

    private var slideFivePromptAndGoals: some View {
        VStack(spacing: 22) {
            Spacer()
            Text("💬")
                .font(.system(size: 56))
            Text("MONEY DATE QUESTION")
                .font(.caption.weight(.bold))
                .tracking(1.3)
                .foregroundStyle(DuetTheme.mint)

            Text("\"\(report.suggestedMoneyDatePrompt)\"")
                .font(.title2.weight(.bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Text("Grab matcha, share your answer, and set next month's vibe together ✨")
                .font(.subheadline)
                .foregroundStyle(Color.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
    }

    private func wrappedMetricBox(title: String, value: String, accent: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(Color.white.opacity(0.7))
            Text(value)
                .font(.headline.weight(.black))
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.09)))
    }
}
