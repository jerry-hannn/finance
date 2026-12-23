import SwiftUI
import DuetCore

/// Friendly Gen-Z couple onboarding screen allowing instant custom setup or exploring with demo data.
struct OnboardingView: View {
    @Environment(DuetAppModel.self) private var model

    @State private var partnerAName = "Alex"
    @State private var partnerAIncome = "5800"
    @State private var partnerBName = "Maya"
    @State private var partnerBIncome = "4200"

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text("duet")
                        .font(.system(size: 50, weight: .black, design: .rounded))
                        .foregroundStyle(DuetTheme.duetGradient)
                    Text("Money for two, without the ick.")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Track net worth, budgets, investments, and split receipts effortlessly — no bank login required.")
                        .font(.subheadline)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                .padding(.top, 36)

                VStack(alignment: .leading, spacing: 14) {
                    Text("SET UP YOUR DUO")
                        .font(.caption2.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(DuetTheme.textMuted)

                    TextField("Partner 1 Name", text: $partnerAName)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.surfaceElevated))
                    TextField("Partner 1 Monthly Take-Home ($)", text: $partnerAIncome)
                        .keyboardType(.decimalPad)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.surfaceElevated))

                    TextField("Partner 2 Name", text: $partnerBName)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.surfaceElevated))
                    TextField("Partner 2 Monthly Take-Home ($)", text: $partnerBIncome)
                        .keyboardType(.decimalPad)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.surfaceElevated))
                }
                .duetCard()

                VStack(spacing: 12) {
                    Button {
                        let profile = CoupleProfile(
                            householdName: "\(partnerAName) & \(partnerBName)",
                            partnerA: Partner(role: .partnerA, name: partnerAName, emoji: "🧢", accentHex: "#34F5C5", monthlyNetIncome: Decimal(string: partnerAIncome) ?? 5000),
                            partnerB: Partner(role: .partnerB, name: partnerBName, emoji: "✨", accentHex: "#B58CFF", monthlyNetIncome: Decimal(string: partnerBIncome) ?? 5000),
                            hasCompletedOnboarding: true
                        )
                        model.startFreshHousehold(profile: profile)
                        DuetHaptics.success()
                    } label: {
                        Text("Start Fresh Together 🚀")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 16).fill(DuetTheme.mint))
                    }

                    Button {
                        model.resetToDemoData()
                        DuetHaptics.tap()
                    } label: {
                        Text("Explore with Demo Couple First ✨")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 16).fill(DuetTheme.surfaceElevated))
                    }
                }
            }
            .padding(20)
        }
        .background(DuetTheme.canvas.ignoresSafeArea())
    }
}
