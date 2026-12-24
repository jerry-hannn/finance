import SwiftUI
import DuetCore

/// Category budgets featuring ideal-pace ticks and rollover carryovers.
struct BudgetsSectionView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var editingProgress: BudgetProgress?
    @State private var showBulkEditor = false

    var body: some View {
        let overview = model.budgetOverview
        VStack(spacing: 14) {
            if overview.items.isEmpty {
                VStack(spacing: 14) {
                    SymbolBadge(systemName: "chart.bar.xaxis", tint: DuetTheme.mint, size: 44)
                    VStack(spacing: 4) {
                        Text("No monthly budget set")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("Set monthly limits for the categories you track.")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    Button {
                        showBulkEditor = true
                        DuetHaptics.tap()
                    } label: {
                        Text("Set Up Monthly Budget")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .background(Capsule().fill(Color.white))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .duetCard()
            } else {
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
                        VStack(alignment: .trailing, spacing: 6) {
                            Button {
                                showBulkEditor = true
                                DuetHaptics.tap()
                            } label: {
                                Text("Edit Budget")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(DuetTheme.surfaceElevated))
                            }
                            Text("\(model.formatWhole(overview.totalSpent)) / \(model.formatWhole(overview.totalEffectiveBudget))")
                                .font(.caption.weight(.semibold))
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
                                            if item.budgetItem.rolloverEnabled && item.rolloverAmount != 0 {
                                                Text(item.rolloverAmount > 0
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

                    Divider().overlay(DuetTheme.separator).padding(.horizontal, 14)

                    Button {
                        showBulkEditor = true
                        DuetHaptics.tap()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(DuetTheme.mint)
                            Text("Edit Categories & Targets")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(DuetTheme.textMuted)
                        }
                        .padding(14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .background(
                    RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                        .fill(DuetTheme.surface)
                        .overlay(RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                )
            }
        }
        .sheet(item: $editingProgress) { progress in
            EditBudgetSheet(progress: progress)
                .environment(model)
        }
        .sheet(isPresented: $showBulkEditor) {
            BulkBudgetEditorSheet()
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

/// Reusable matte-obsidian monthly budget editor shared by Onboarding and Plan -> Budgets -> Edit All.
struct MonthlyBudgetDraftEditor: View {
    let categories: [FinanceCategory]
    @Binding var draftAmounts: [UUID: String]
    let currencyCode: String

    @State private var quickTotalText = ""
    @FocusState private var isFieldFocused: Bool

    private let quickPresets: [Int] = [3000, 4500, 6000, 8000]

    private var budgetableCategories: [FinanceCategory] {
        categories.filter { !$0.isExcludedFromBudget && !$0.isIncome }
    }

    private var parsedQuickTotal: Decimal {
        let cleaned = quickTotalText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return max(0, Decimal(string: cleaned) ?? 0)
    }

    private var liveTotal: Decimal {
        Self.totalAmount(from: draftAmounts, categories: budgetableCategories)
    }

    private var activeCategoryCount: Int {
        budgetableCategories.filter { Self.parseAmount(draftAmounts[$0.id]) > 0 }.count
    }

    var body: some View {
        VStack(spacing: 14) {
            // Live Total + Quick Auto-Split Card
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel("Monthly Household Budget")
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(CurrencyFormatter.formatWhole(liveTotal, currencyCode: currencyCode))
                                .font(.system(size: 32, weight: .bold))
                                .tracking(-0.7)
                                .monospacedDigit()
                                .foregroundStyle(liveTotal > 0 ? DuetTheme.textPrimary : DuetTheme.textMuted)
                            Text("/ mo")
                                .font(.subheadline)
                                .foregroundStyle(DuetTheme.textMuted)
                        }
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 6) {
                        Text(activeCategoryCount > 0
                             ? "\(activeCategoryCount) \(activeCategoryCount == 1 ? "category" : "categories")"
                             : "Not set")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(activeCategoryCount > 0 ? DuetTheme.mint : DuetTheme.textMuted)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill(activeCategoryCount > 0 ? DuetTheme.mint.opacity(0.14) : DuetTheme.surfaceElevated)
                            )

                        if liveTotal > 0 {
                            Button("Clear") {
                                draftAmounts = [:]
                                quickTotalText = ""
                                DuetHaptics.tap()
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                        }
                    }
                }

                Divider().overlay(DuetTheme.separator)

                VStack(alignment: .leading, spacing: 10) {
                    Text("AUTO-FILL FROM A MONTHLY TOTAL")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(DuetTheme.textMuted)

                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            Text("$")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textMuted)
                            TextField("e.g. 5000", text: $quickTotalText)
                                .font(.subheadline.monospacedDigit())
                                .keyboardType(.numberPad)
                                .focused($isFieldFocused)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(DuetTheme.surfaceElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75)
                                )
                        )

                        Button {
                            applySuggestedTotal(parsedQuickTotal)
                            isFieldFocused = false
                        } label: {
                            Text("Auto-Split")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(parsedQuickTotal > 0 ? DuetTheme.canvas : DuetTheme.textMuted)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(parsedQuickTotal > 0 ? Color.white : DuetTheme.surfaceElevated)
                                )
                        }
                        .disabled(parsedQuickTotal <= 0)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quickPresets, id: \.self) { preset in
                                let isMatch = liveTotal == Decimal(preset)
                                Button {
                                    quickTotalText = "\(preset)"
                                    applySuggestedTotal(Decimal(preset))
                                    isFieldFocused = false
                                } label: {
                                    Text(CurrencyFormatter.formatWhole(Decimal(preset), currencyCode: currencyCode))
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(isMatch ? DuetTheme.canvas : DuetTheme.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(
                                            Capsule().fill(isMatch ? Color.white : DuetTheme.surfaceElevated)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .duetCard()

            // Per-Category Targets Card
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    SectionLabel("Category Targets")
                    Spacer()
                    Text("Leave blank to skip")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

                ForEach(Array(budgetableCategories.enumerated()), id: \.element.id) { idx, category in
                    if idx > 0 {
                        Divider().overlay(DuetTheme.separator).padding(.horizontal, 16)
                    }
                    HStack(spacing: 12) {
                        CategoryBadge(category: category, size: 32)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(category.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DuetTheme.textPrimary)
                                .lineLimit(1)
                            Text(category.group.rawValue)
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textMuted)
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 4) {
                            Text("$")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.textMuted)
                            TextField("0", text: binding(for: category.id))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.numberPad)
                                .focused($isFieldFocused)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(width: 104)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(DuetTheme.surfaceElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(
                                            Self.parseAmount(draftAmounts[category.id]) > 0
                                                ? DuetTheme.borderHighlight
                                                : DuetTheme.borderSubtle,
                                            lineWidth: 0.75
                                        )
                                )
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .padding(.bottom, 4)
            }
            .background(
                RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                    .fill(DuetTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                            .strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75)
                    )
            )
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    isFieldFocused = false
                }
                .font(.subheadline.weight(.semibold))
            }
        }
    }

    private func binding(for categoryId: UUID) -> Binding<String> {
        Binding(
            get: { draftAmounts[categoryId] ?? "" },
            set: { newValue in
                let filtered = newValue.filter { $0.isNumber || $0 == "." }
                draftAmounts[categoryId] = filtered
            }
        )
    }

    private func applySuggestedTotal(_ total: Decimal) {
        let map = BudgetEngine.suggestedAllocations(forTotal: total, categories: budgetableCategories)
        var next: [UUID: String] = [:]
        for (id, value) in map {
            let whole = Int(NSDecimalNumber(decimal: value).doubleValue.rounded())
            if whole > 0 {
                next[id] = "\(whole)"
            }
        }
        draftAmounts = next
        DuetHaptics.tap()
    }

    static func parseAmount(_ raw: String?) -> Decimal {
        guard let raw else { return 0 }
        let cleaned = raw.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let value = Decimal(string: cleaned), value > 0 else { return 0 }
        return CurrencyFormatter.roundCents(value)
    }

    static func totalAmount(from draftAmounts: [UUID: String], categories: [FinanceCategory]) -> Decimal {
        let validIds = Set(categories.filter { !$0.isExcludedFromBudget && !$0.isIncome }.map(\.id))
        return validIds.reduce(Decimal(0)) { partial, id in
            partial + parseAmount(draftAmounts[id])
        }
    }

    static func initialDrafts(from budgets: [BudgetItem]) -> [UUID: String] {
        var map: [UUID: String] = [:]
        for item in budgets where item.monthlyLimit > 0 {
            let ns = NSDecimalNumber(decimal: item.monthlyLimit)
            let doubleVal = ns.doubleValue
            if doubleVal.rounded() == doubleVal {
                map[item.categoryId] = "\(Int(doubleVal))"
            } else {
                map[item.categoryId] = "\(item.monthlyLimit)"
            }
        }
        return map
    }

    static func buildBudgetItems(
        from draftAmounts: [UUID: String],
        existingBudgets: [BudgetItem] = [],
        categories: [FinanceCategory]
    ) -> [BudgetItem] {
        let existingByCategory = Dictionary(uniqueKeysWithValues: existingBudgets.map { ($0.categoryId, $0) })
        return categories
            .filter { !$0.isExcludedFromBudget && !$0.isIncome }
            .compactMap { cat in
                let limit = parseAmount(draftAmounts[cat.id])
                guard limit > 0 else { return nil }
                if let existing = existingByCategory[cat.id] {
                    return BudgetItem(
                        id: existing.id,
                        categoryId: cat.id,
                        monthlyLimit: limit,
                        rolloverEnabled: existing.rolloverEnabled,
                        startingRollover: existing.startingRollover
                    )
                }
                return BudgetItem(categoryId: cat.id, monthlyLimit: limit, rolloverEnabled: false)
            }
    }
}

/// Full-sheet bulk monthly budget setup/editor accessible from Plan -> Budgets and Dashboard.
struct BulkBudgetEditorSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var draftAmounts: [UUID: String] = [:]
    @State private var didLoad = false

    private var liveTotal: Decimal {
        MonthlyBudgetDraftEditor.totalAmount(from: draftAmounts, categories: model.data.categories)
    }

    private func saveBudgets() {
        let items = MonthlyBudgetDraftEditor.buildBudgetItems(
            from: draftAmounts,
            existingBudgets: model.data.budgets,
            categories: model.data.categories
        )
        model.replaceBudgets(items)
        DuetHaptics.success()
        dismiss()
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                MonthlyBudgetDraftEditor(
                    categories: model.data.categories,
                    draftAmounts: $draftAmounts,
                    currencyCode: model.profile.currencyCode
                )
                .padding(16)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(DuetTheme.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Divider().overlay(DuetTheme.separator)
                    Button(action: saveBudgets) {
                        Text(liveTotal > 0
                             ? "Save \(model.formatWhole(liveTotal))/mo Budget"
                             : "Clear Budget")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .background(DuetTheme.canvas.opacity(0.96))
            }
            .navigationTitle("Monthly Budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: saveBudgets)
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                if !didLoad {
                    draftAmounts = MonthlyBudgetDraftEditor.initialDrafts(from: model.data.budgets)
                    didLoad = true
                }
            }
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
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        CategoryBadge(category: progress.category, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(progress.category.name)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("Monthly household budget target")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                        Spacer()
                    }
                    .duetCard(padding: 14)

                    VStack(alignment: .leading, spacing: 14) {
                        DuetCurrencyField(
                            label: "Monthly Target",
                            placeholder: "400",
                            text: $limitText
                        )

                        Divider().overlay(DuetTheme.separator)

                        Toggle(isOn: $rolloverEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Rollover Unused Balance")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("Carry leftover budget into next month")
                                    .font(.caption)
                                    .foregroundStyle(DuetTheme.textSecondary)
                            }
                        }
                        .tint(DuetTheme.mint)
                    }
                    .duetCard()

                    Button {
                        let cleaned = limitText.replacingOccurrences(of: ",", with: "")
                        if let dec = Decimal(string: cleaned), dec > 0 {
                            var updated = progress.budgetItem
                            updated.monthlyLimit = dec
                            updated.rolloverEnabled = rolloverEnabled
                            model.upsertBudget(updated)
                        } else {
                            model.deleteBudget(categoryId: progress.category.id)
                        }
                        DuetHaptics.success()
                        dismiss()
                    } label: {
                        Text("Save Budget")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                    }

                    Button(role: .destructive) {
                        model.deleteBudget(categoryId: progress.category.id)
                        DuetHaptics.tap()
                        dismiss()
                    } label: {
                        Text("Remove Category from Budget")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.coral)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Edit Budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
