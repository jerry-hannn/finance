import SwiftUI
import DuetCore

/// Category budgets featuring Copilot-style ideal-pace needles and Monarch-style rollover carryovers.
struct BudgetsSectionView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var editingProgress: BudgetProgress?

    var body: some View {
        let overview = model.budgetOverview
        VStack(spacing: 14) {
            // Summary Card
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("MONTHLY BUDGET (\(model.activeLens.displayName(for: model.profile).uppercased()))")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)
                        Text(model.formatWhole(overview.totalRemaining))
                            .font(.system(size: 32, weight: .black, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(overview.totalRemaining >= 0 ? DuetTheme.mint : DuetTheme.coral)
                        Text(overview.totalRemaining >= 0 ? "left to spend" : "over monthly budget")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(model.formatWhole(overview.totalSpent)) / \(model.formatWhole(overview.totalEffectiveBudget))")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("Day pace: \(Int(overview.idealPaceRatio * 100))%")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.cyan)
                    }
                }

                budgetProgressBar(
                    ratio: overview.progressRatio,
                    idealRatio: overview.idealPaceRatio,
                    tint: color(for: overview.overallStatus),
                    height: 11
                )
            }
            .duetCard(glow: color(for: overview.overallStatus))

            // Category rows
            ForEach(overview.items) { item in
                Button {
                    editingProgress = item
                    DuetHaptics.tap()
                } label: {
                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            CategoryBadge(category: item.category, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.category.name)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(DuetTheme.textPrimary)
                                    if item.budgetItem.rolloverEnabled {
                                        Text(item.rolloverAmount >= 0
                                             ? "↻ +\(model.formatWhole(item.rolloverAmount))"
                                             : "↻ \(model.formatWhole(item.rolloverAmount))")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(DuetTheme.cyan)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(DuetTheme.cyan.opacity(0.14)))
                                    }
                                }
                                Text("\(model.formatWhole(item.spent)) of \(model.formatWhole(item.effectiveLimit))")
                                    .font(.caption)
                                    .foregroundStyle(DuetTheme.textSecondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(model.formatWhole(item.remaining))
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(item.remaining >= 0 ? DuetTheme.textPrimary : DuetTheme.coral)
                                Text(item.status.label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(color(for: item.status))
                            }
                        }

                        budgetProgressBar(
                            ratio: item.progressRatio,
                            idealRatio: item.idealPaceRatio,
                            tint: color(for: item.status),
                            height: 7
                        )
                    }
                    .duetCard(padding: 14)
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(item: $editingProgress) { progress in
            EditBudgetSheet(progress: progress)
                .environment(model)
        }
    }

    private func budgetProgressBar(ratio: Double, idealRatio: Double, tint: Color, height: CGFloat) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: height)

                Capsule()
                    .fill(tint)
                    .frame(width: min(geo.size.width, max(6, geo.size.width * min(ratio, 1.0))), height: height)

                // Copilot-style vertical "today" pace marker
                if idealRatio > 0 && idealRatio < 1 {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 2, height: height + 6)
                        .offset(x: geo.size.width * idealRatio - 1)
                }
            }
        }
        .frame(height: height + 6)
    }

    private func color(for status: BudgetPaceStatus) -> Color {
        switch status {
        case .onTrack: return DuetTheme.mint
        case .watchPace: return DuetTheme.amber
        case .overBudget: return DuetTheme.coral
        }
    }
}

struct EditBudgetSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let progress: BudgetProgress
    @State private var limitText: String
    @State private var rolloverEnabled: Bool

    init(progress: BudgetProgress) {
        self.progress = progress
        _limitText = State(initialValue: "\(progress.budgetItem.monthlyLimit)")
        _rolloverEnabled = State(initialValue: progress.budgetItem.rolloverEnabled)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Category") {
                    HStack(spacing: 12) {
                        CategoryBadge(category: progress.category, size: 38)
                        Text(progress.category.name)
                            .font(.headline)
                    }
                }

                Section("Household Monthly Target") {
                    HStack {
                        Text("$")
                        TextField("0", text: $limitText)
                            .keyboardType(.decimalPad)
                    }
                    Toggle("Rollover unused balance to next month", isOn: $rolloverEnabled)
                        .tint(DuetTheme.mint)
                }

                Section {
                    Text("When viewing an individual partner lens, Duet automatically scales shared category targets using your split ratio.")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
            }
            .navigationTitle("Edit Budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var updated = progress.budgetItem
                        if let dec = Decimal(string: limitText), dec >= 0 {
                            updated.monthlyLimit = dec
                        }
                        updated.rolloverEnabled = rolloverEnabled
                        model.upsertBudget(updated)
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
