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

    var body: some View {
        NavigationStack {
            Form {
                Section("Goal Details") {
                    TextField("Goal name (e.g. Italy Trip)", text: $name)
                    TextField("Target Amount ($)", text: $targetText).keyboardType(.decimalPad)
                    TextField("Already Saved ($)", text: $currentText).keyboardType(.decimalPad)
                    TextField("Monthly Target ($)", text: $monthlyText).keyboardType(.decimalPad)
                }

                Section("Icon") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(icons, id: \.self) { icon in
                                let selected = iconName == icon
                                Button {
                                    iconName = icon
                                } label: {
                                    Image(systemName: icon)
                                        .font(.subheadline)
                                        .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textSecondary)
                                        .frame(width: 36, height: 36)
                                        .background(Circle().fill(selected ? Color.white : DuetTheme.surfaceElevated))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Accent Color") {
                    HStack(spacing: 14) {
                        ForEach(palette, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(.white, lineWidth: colorHex == hex ? 2.5 : 0))
                                .onTapGesture { colorHex = hex }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("New Shared Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        guard !name.isEmpty, let target = Decimal(string: targetText), target > 0 else { return }
                        let goal = FinancialGoal(
                            name: name,
                            iconName: iconName,
                            colorHex: colorHex,
                            targetAmount: target,
                            currentAmount: Decimal(string: currentText) ?? 0,
                            monthlyContributionTarget: Decimal(string: monthlyText) ?? 0
                        )
                        model.addGoal(goal)
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(name.isEmpty || (Decimal(string: targetText) ?? 0) <= 0)
                }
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

    var body: some View {
        NavigationStack {
            Form {
                Section(goal.name) {
                    Picker("Contributor", selection: $partner) {
                        Text(model.profile.partnerA.name).tag(PartnerRole.partnerA)
                        Text(model.profile.partnerB.name).tag(PartnerRole.partnerB)
                    }
                    TextField("Contribution Amount ($)", text: $amountText)
                        .keyboardType(.decimalPad)
                    TextField("Note (optional)", text: $note)
                }
            }
            .navigationTitle("Add Funds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let amt = Decimal(string: amountText), amt > 0 else { return }
                        model.contributeToGoal(goalId: goal.id, partner: partner, amount: amt, note: note)
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                partner = model.profile.activeUserRole
            }
        }
        .presentationDetents([.medium])
    }
}
