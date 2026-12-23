import SwiftUI
import DuetCore

/// Category budgets featuring ideal-pace ticks and rollover carryovers.
struct BudgetsSectionView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var editingProgress: BudgetProgress?

    var body: some View {
        let overview = model.budgetOverview
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        SectionLabel("Monthly Budget · \(model.activeLens.displayName(for: model.profile))")
                        Text(model.formatWhole(overview.totalRemaining))
                            .font(.system(size: 30, weight: .semibold))
                            .tracking(-0.6)
                            .monospacedDigit()
                            .foregroundStyle(overview.totalRemaining >= 0 ? DuetTheme.textPrimary : DuetTheme.coral)
                        Text(overview.totalRemaining >= 0 ? "remaining" : "over monthly budget")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(model.formatWhole(overview.totalSpent)) / \(model.formatWhole(overview.totalEffectiveBudget))")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("Ideal pace \(Int(overview.idealPaceRatio * 100))%")
                            .font(.caption2)
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }

                budgetProgressBar(
                    ratio: overview.progressRatio,
                    idealRatio: overview.idealPaceRatio,
                    tint: color(for: overview.overallStatus),
                    height: 8
                )
            }
            .duetCard()

            // Grouped categories card
            VStack(spacing: 0) {
                ForEach(Array(overview.items.enumerated()), id: \.element.id) { idx, item in
                    if idx > 0 {
                        Divider().overlay(DuetTheme.separator).padding(.horizontal, 14)
                    }
                    Button {
                        editingProgress = item
                        DuetHaptics.tap()
                    } label: {
                        VStack(spacing: 10) {
                            HStack(spacing: 12) {
                                CategoryBadge(category: item.category, size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(item.category.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(DuetTheme.textPrimary)
                                        if item.budgetItem.rolloverEnabled {
                                            Text(item.rolloverAmount >= 0
                                                 ? "+\(model.formatWhole(item.rolloverAmount)) rollover"
                                                 : "\(model.formatWhole(item.rolloverAmount)) rollover")
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(DuetTheme.cyan)
                                        }
                                    }
                                    Text("\(model.formatWhole(item.spent)) of \(model.formatWhole(item.effectiveLimit))")
                                        .font(.caption)
                                        .foregroundStyle(DuetTheme.textSecondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(model.formatWhole(item.remaining))
                                        .font(.subheadline.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(item.remaining >= 0 ? DuetTheme.textPrimary : DuetTheme.coral)
                                    Text(item.status.label)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(color(for: item.status))
                                }
                            }

                            budgetProgressBar(
                                ratio: item.progressRatio,
                                idealRatio: item.idealPaceRatio,
                                tint: color(for: item.status),
                                height: 5
                            )
                        }
                        .padding(14)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                    .fill(DuetTheme.surface)
                    .overlay(RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
            )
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
                    .fill(Color.white.opacity(0.07))
                    .frame(height: height)

                Capsule()
                    .fill(tint)
                    .frame(width: min(geo.size.width, max(4, geo.size.width * min(ratio, 1.0))), height: height)

                if idealRatio > 0 && idealRatio < 1 {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.white.opacity(0.65))
                        .frame(width: 1.5, height: height + 6)
                        .offset(x: geo.size.width * idealRatio - 0.75)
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
                        CategoryBadge(category: progress.category, size: 34)
                        Text(progress.category.name)
                            .font(.subheadline.weight(.semibold))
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
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
