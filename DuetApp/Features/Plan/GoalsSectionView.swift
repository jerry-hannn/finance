import SwiftUI
import DuetCore

/// Shared couple savings goals with partner contribution breakdown, milestone badges, ETA calculator, and quick contribute.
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
                    Text("TOTAL GOAL PROGRESS")
                        .font(.caption2.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(DuetTheme.textMuted)
                    Text(model.formatWhole(totalSaved))
                        .font(.system(size: 30, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.mint)
                    Text("of \(model.formatWhole(totalTarget)) across \(model.data.goals.count) goals")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                Spacer()
                Button {
                    showAddGoal = true
                } label: {
                    Label("New Goal", systemImage: "plus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DuetTheme.canvas)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(DuetTheme.mint))
                }
            }
            .duetCard(glow: DuetTheme.mint)

            ForEach(model.data.goals) { goal in
                let tint = Color(hex: goal.colorHex)
                let aTotal = goal.contributedAmount(by: .partnerA)
                let bTotal = goal.contributedAmount(by: .partnerB)

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        ZStack {
                            ProgressRingView(progress: goal.progressRatio, color: tint, lineWidth: 6, size: 58)
                            Text(goal.emoji).font(.title2)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(goal.name)
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                if let badge = goal.milestoneBadge {
                                    Text(badge)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(tint)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(tint.opacity(0.16)))
                                }
                            }
                            Text("\(model.formatWhole(goal.currentAmount)) of \(model.formatWhole(goal.targetAmount)) • \(Int(goal.progressRatio * 100))%")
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

                    HStack {
                        Text("\(model.profile.partnerA.emoji) \(model.formatWhole(aTotal))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color(hex: model.profile.partnerA.accentHex))
                        Text("•").foregroundStyle(DuetTheme.textMuted)
                        Text("\(model.profile.partnerB.emoji) \(model.formatWhole(bTotal))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color(hex: model.profile.partnerB.accentHex))
                        Spacer()
                        Button {
                            contributingGoal = goal
                            DuetHaptics.tap()
                        } label: {
                            Text("+ Add Funds")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(DuetTheme.canvas)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(tint))
                        }
                    }
                }
                .duetCard(glow: tint, padding: 15)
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
    @State private var emoji = "✈️"
    @State private var targetText = ""
    @State private var currentText = "0"
    @State private var monthlyText = "300"
    @State private var colorHex = "#34F5C5"

    private let palette = ["#34F5C5", "#FF6B8B", "#B58CFF", "#FFD166", "#4CC9F0"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Goal Details") {
                    TextField("Goal name (e.g. Italy Summer Trip)", text: $name)
                    TextField("Emoji", text: $emoji)
                    TextField("Target Amount ($)", text: $targetText).keyboardType(.decimalPad)
                    TextField("Already Saved ($)", text: $currentText).keyboardType(.decimalPad)
                    TextField("Monthly Target ($)", text: $monthlyText).keyboardType(.decimalPad)
                }

                Section("Accent Color") {
                    HStack(spacing: 14) {
                        ForEach(palette, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 30, height: 30)
                                .overlay(Circle().strokeBorder(.white, lineWidth: colorHex == hex ? 3 : 0))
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
                            emoji: emoji.isEmpty ? "✨" : emoji,
                            colorHex: colorHex,
                            targetAmount: target,
                            currentAmount: Decimal(string: currentText) ?? 0,
                            monthlyContributionTarget: Decimal(string: monthlyText) ?? 0
                        )
                        model.addGoal(goal)
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.bold)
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
                Section("\(goal.emoji) \(goal.name)") {
                    Picker("Contributor", selection: $partner) {
                        Text("\(model.profile.partnerA.emoji) \(model.profile.partnerA.name)").tag(PartnerRole.partnerA)
                        Text("\(model.profile.partnerB.emoji) \(model.profile.partnerB.name)").tag(PartnerRole.partnerB)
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
                    .fontWeight(.bold)
                }
            }
            .onAppear {
                partner = model.profile.activeUserRole
            }
        }
        .presentationDetents([.medium])
    }
}
