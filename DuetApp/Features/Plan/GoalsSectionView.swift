import SwiftUI
import DuetCore

/// Shared couple savings goals with partner contribution breakdown, milestone status, ETA calculator, and quick contribute.
struct GoalsSectionView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var showAddGoal = false
    @State private var contributingGoal: FinancialGoal?

    var body: some View {
        let totalSaved = model.data.goals.reduce(Decimal(0)) { $0 + $1.currentAmount }
        let totalTarget = model.data.goals.reduce(Decimal(0)) { $0 + $1.targetAmount }

        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    SectionLabel("Total Goal Progress")
                    Text(model.formatWhole(totalSaved))
                        .font(.system(size: 30, weight: .semibold))
                        .tracking(-0.6)
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("of \(model.formatWhole(totalTarget)) across \(model.data.goals.count) goals")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                Spacer()
                Button {
                    showAddGoal = true
                } label: {
                    Label("New Goal", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DuetTheme.canvas)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white))
                }
            }
            .duetCard()

            ForEach(model.data.goals) { goal in
                let tint = Color(hex: goal.colorHex)
                let aTotal = goal.contributedAmount(by: .partnerA)
                let bTotal = goal.contributedAmount(by: .partnerB)

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        ZStack {
                            ProgressRingView(progress: goal.progressRatio, color: tint, lineWidth: 5, size: 50)
                            Image(systemName: goal.iconName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(tint)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(goal.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                if let badge = goal.milestoneBadge {
                                    Text(badge)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(tint)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(tint.opacity(0.12)))
                                }
                            }
                            Text("\(model.formatWhole(goal.currentAmount)) of \(model.formatWhole(goal.targetAmount)) · \(Int(goal.progressRatio * 100))%")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                            if let months = goal.estimatedMonthsRemaining, !goal.isCompleted {
                                Text("Est. \(months) mo left at \(model.formatWhole(goal.monthlyContributionTarget))/mo")
                                    .font(.caption2)
                                    .foregroundStyle(DuetTheme.textMuted)
                            }
                        }

                        Spacer()
                    }

                    Divider().overlay(DuetTheme.separator)

                    HStack {
                        HStack(spacing: 5) {
                            PartnerAvatar(partner: model.profile.partnerA, size: 18)
                            Text(model.formatWhole(aTotal))
                                .font(.caption2.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                        Text("·").foregroundStyle(DuetTheme.textMuted)
                        HStack(spacing: 5) {
                            PartnerAvatar(partner: model.profile.partnerB, size: 18)
                            Text(model.formatWhole(bTotal))
                                .font(.caption2.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                        Spacer()
                        Button {
                            contributingGoal = goal
                            DuetHaptics.tap()
                        } label: {
                            Text("Contribute")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(DuetTheme.surfaceElevated))
                        }
                    }
                }
                .duetCard(padding: 15)
                .contextMenu {
                    Button(role: .destructive) {
                        model.deleteGoal(id: goal.id)
                    } label: {
                        Label("Delete Goal", systemImage: "trash")
                    }
                }
            }
        }
        .sheet(isPresented: $showAddGoal) {
            AddGoalSheet()
                .environment(model)
        }
        .sheet(item: $contributingGoal) { goal in
            ContributeGoalSheet(goal: goal)
                .environment(model)
        }
    }
}

struct AddGoalSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var iconName = "airplane"
    @State private var targetText = ""
    @State private var currentText = "0"
    @State private var monthlyText = "300"
    @State private var colorHex = "#34D399"

    private let palette = ["#34D399", "#60A5FA", "#A78BFA", "#FBBF24", "#F87171"]
    private let icons = ["airplane", "shield.checkered", "sofa.fill", "house.fill", "car.fill", "heart.fill", "graduationcap.fill", "star.fill"]

    private var canCreate: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (Decimal(string: targetText.replacingOccurrences(of: ",", with: "")) ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Goal Details")

                        DuetLabeledField(
                            label: "Goal Name",
                            placeholder: "e.g. Italy Trip, Emergency Fund",
                            text: $name
                        )

                        DuetCurrencyField(label: "Target Amount", placeholder: "5000", text: $targetText)

                        HStack(spacing: 10) {
                            DuetCurrencyField(label: "Already Saved", placeholder: "0", text: $currentText)
                            DuetCurrencyField(label: "Monthly Target", placeholder: "300", text: $monthlyText)
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Appearance")

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(icons, id: \.self) { icon in
                                    let selected = iconName == icon
                                    Button {
                                        iconName = icon
                                        DuetHaptics.tap()
                                    } label: {
                                        Image(systemName: icon)
                                            .font(.subheadline)
                                            .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textSecondary)
                                            .frame(width: 38, height: 38)
                                            .background(Circle().fill(selected ? Color.white : DuetTheme.surfaceElevated))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }

                        Divider().overlay(DuetTheme.separator)

                        HStack(spacing: 14) {
                            ForEach(palette, id: \.self) { hex in
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 28, height: 28)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: colorHex == hex ? 2.5 : 0))
                                    .onTapGesture {
                                        colorHex = hex
                                        DuetHaptics.tap()
                                    }
                            }
                        }
                    }
                    .duetCard()

                    Button {
                        guard let target = Decimal(string: targetText.replacingOccurrences(of: ",", with: "")), target > 0 else { return }
                        let goal = FinancialGoal(
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            iconName: iconName,
                            colorHex: colorHex,
                            targetAmount: target,
                            currentAmount: Decimal(string: currentText.replacingOccurrences(of: ",", with: "")) ?? 0,
                            monthlyContributionTarget: Decimal(string: monthlyText.replacingOccurrences(of: ",", with: "")) ?? 0
                        )
                        model.addGoal(goal)
                        DuetHaptics.success()
                        dismiss()
                    } label: {
                        Text("Create Shared Goal")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(canCreate ? Color.white : Color.white.opacity(0.3))
                            )
                    }
                    .disabled(!canCreate)
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("New Shared Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

struct ContributeGoalSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let goal: FinancialGoal
    @State private var partner: PartnerRole = .partnerA
    @State private var amountText = "100"
    @State private var note = ""

    private var canAdd: Bool {
        (Decimal(string: amountText.replacingOccurrences(of: ",", with: "")) ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            SymbolBadge(systemName: goal.iconName, tint: Color(hex: goal.colorHex), size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(goal.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("\(model.formatWhole(goal.currentAmount)) of \(model.formatWhole(goal.targetAmount)) saved")
                                    .font(.caption)
                                    .foregroundStyle(DuetTheme.textSecondary)
                            }
                        }

                        Divider().overlay(DuetTheme.separator)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("CONTRIBUTOR")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            Picker("Contributor", selection: $partner) {
                                Text(model.profile.partnerA.name).tag(PartnerRole.partnerA)
                                Text(model.profile.partnerB.name).tag(PartnerRole.partnerB)
                            }
                            .pickerStyle(.segmented)
                        }

                        DuetCurrencyField(label: "Contribution Amount", placeholder: "100", text: $amountText)
                        DuetLabeledField(label: "Note (Optional)", placeholder: "e.g. Monthly transfer", text: $note)
                    }
                    .duetCard()

                    Button {
                        guard let amt = Decimal(string: amountText.replacingOccurrences(of: ",", with: "")), amt > 0 else { return }
                        model.contributeToGoal(goalId: goal.id, partner: partner, amount: amt, note: note)
                        DuetHaptics.success()
                        dismiss()
                    } label: {
                        Text("Add Funds")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(canAdd ? Color.white : Color.white.opacity(0.3))
                            )
                    }
                    .disabled(!canAdd)
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Add Funds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear {
                partner = model.profile.activeUserRole
            }
        }
        .presentationDetents([.medium, .large])
    }
}
