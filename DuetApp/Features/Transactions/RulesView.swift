import SwiftUI
import DuetCore

/// Matte-obsidian merchant auto-categorization and auto-split rules manager.
struct RulesView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var showAddRule = false
    @State private var ruleName = ""
    @State private var pattern = ""
    @State private var matchType: RuleMatchType = .contains
    @State private var categoryId: UUID = DefaultCategories.groceriesId
    @State private var splitMode: SplitMode = .even
    @State private var autoReview = true
    @State private var applyRetroactively = true

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    Text("Rules automatically categorize and split incoming expenses (Plaid, CSV, or manual) whenever a merchant matches.")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .duetCard(padding: 14)

                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Active Rules (\(model.data.rules.count))")

                        if model.data.rules.isEmpty {
                            Text("No auto-split rules yet. Tap + to create one (for example, auto-split Trader Joe's 50/50).")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(Array(model.data.rules.enumerated()), id: \.element.id) { idx, rule in
                                if idx > 0 { Divider().overlay(DuetTheme.separator) }
                                HStack(spacing: 12) {
                                    if let catId = rule.assignCategoryId {
                                        CategoryBadge(category: model.category(for: catId), size: 34)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(rule.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(DuetTheme.textPrimary)
                                        Text("Merchant \(rule.matchType.displayName.lowercased()) \"\(rule.merchantPattern)\"")
                                            .font(.caption2)
                                            .foregroundStyle(DuetTheme.textSecondary)
                                    }
                                    Spacer()
                                    if let mode = rule.assignSplitMode {
                                        SplitModeBadge(mode: mode)
                                    }
                                    Button(role: .destructive) {
                                        model.deleteRule(id: rule.id)
                                        DuetHaptics.tap()
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundStyle(DuetTheme.textMuted)
                                            .padding(6)
                                    }
                                }
                            }
                        }
                    }
                    .duetCard()
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Auto-Split Rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddRule = true
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(Color.white)
                    }
                }
            }
            .sheet(isPresented: $showAddRule) {
                addRuleSheet
            }
        }
    }

    private var addRuleSheet: some View {
        let canSave = !pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("When a Merchant Matches")

                        DuetLabeledField(
                            label: "Rule Name",
                            placeholder: "e.g. Trader Joe's 50/50",
                            text: $ruleName
                        )

                        DuetLabeledField(
                            label: "Merchant Keyword",
                            placeholder: "e.g. trader joe",
                            text: $pattern,
                            helper: "Case-insensitive text to match against transaction names.",
                            disableAutocap: true
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("MATCH TYPE")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            Picker("Match Type", selection: $matchType) {
                                ForEach(RuleMatchType.allCases) { m in
                                    Text(m.displayName).tag(m)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Automatically Apply")

                        VStack(alignment: .leading, spacing: 6) {
                            Text("CATEGORY")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            HStack {
                                Picker("Category", selection: $categoryId) {
                                    ForEach(model.data.categories.filter { !$0.isIncome }) { cat in
                                        Text(cat.name).tag(cat.id)
                                    }
                                }
                                .tint(DuetTheme.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("SPLIT MODE")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            HStack {
                                Picker("Split Mode", selection: $splitMode) {
                                    ForEach([SplitMode.even, .incomeProportional, .personal, .treat, .paidForPartner]) { mode in
                                        Text(mode.displayName).tag(mode)
                                    }
                                }
                                .tint(DuetTheme.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }

                        Divider().overlay(DuetTheme.separator)

                        Toggle("Skip Swipe-to-Sort (auto-review)", isOn: $autoReview)
                            .font(.subheadline)
                            .foregroundStyle(DuetTheme.textPrimary)
                            .tint(DuetTheme.mint)

                        Toggle("Apply to existing transactions", isOn: $applyRetroactively)
                            .font(.subheadline)
                            .foregroundStyle(DuetTheme.textPrimary)
                            .tint(DuetTheme.mint)
                    }
                    .duetCard()

                    Button {
                        let cleanPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanPattern.isEmpty else { return }
                        let rule = TransactionRule(
                            name: ruleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? cleanPattern : ruleName.trimmingCharacters(in: .whitespacesAndNewlines),
                            merchantPattern: cleanPattern,
                            matchType: matchType,
                            assignCategoryId: categoryId,
                            assignSplitMode: splitMode,
                            autoMarkReviewed: autoReview
                        )
                        model.addRule(rule, applyRetroactively: applyRetroactively)
                        ruleName = ""
                        pattern = ""
                        DuetHaptics.success()
                        showAddRule = false
                    } label: {
                        Text("Save Rule")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(canSave ? Color.white : Color.white.opacity(0.3))
                            )
                    }
                    .disabled(!canSave)
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("New Auto-Split Rule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showAddRule = false }
                }
            }
        }
    }
}
