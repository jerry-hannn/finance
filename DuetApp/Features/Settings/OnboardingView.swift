import SwiftUI
import DuetCore

/// Clean onboarding flow allowing instant custom couple setup or exploring with sample data.
struct OnboardingView: View {
    @Environment(DuetAppModel.self) private var model

    @State private var partnerAName = "Alex"
    @State private var partnerAIncome = "5800"
    @State private var partnerBName = "Maya"
    @State private var partnerBIncome = "4200"

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Text("duet")
                        .font(.system(size: 42, weight: .bold))
                        .tracking(-1.2)
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Shared finances, without the friction.")
                        .font(.headline.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Track net worth, budgets, investments, and itemized splits together — offline and private.")
                        .font(.subheadline)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                .padding(.top, 40)

                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel("Your Household")

                    TextField("Partner 1 Name", text: $partnerAName)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                    TextField("Partner 1 Monthly Take-Home ($)", text: $partnerAIncome)
                        .keyboardType(.decimalPad)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))

                    Divider().overlay(DuetTheme.separator).padding(.vertical, 2)

                    TextField("Partner 2 Name", text: $partnerBName)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                    TextField("Partner 2 Monthly Take-Home ($)", text: $partnerBIncome)
                        .keyboardType(.decimalPad)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                }
                .duetCard()

                VStack(spacing: 10) {
                    Button {
                        let profile = CoupleProfile(
                            householdName: "\(partnerAName) & \(partnerBName)",
                            partnerA: Partner(role: .partnerA, name: partnerAName, accentHex: "#34D399", monthlyNetIncome: Decimal(string: partnerAIncome) ?? 5000),
                            partnerB: Partner(role: .partnerB, name: partnerBName, accentHex: "#A78BFA", monthlyNetIncome: Decimal(string: partnerBIncome) ?? 5000),
                            hasCompletedOnboarding: true
                        )
                        model.startFreshHousehold(profile: profile)
                        DuetHaptics.success()
                    } label: {
                        Text("Get Started")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                    }

                    Button {
                        model.resetToDemoData()
                        DuetHaptics.tap()
                    } label: {
                        Text("Explore Demo Household")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(DuetTheme.surface)
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                            )
                    }
                }
            }
            .padding(20)
        }
        .background(DuetTheme.canvas.ignoresSafeArea())
    }
}
