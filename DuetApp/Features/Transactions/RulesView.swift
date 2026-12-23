import SwiftUI
import DuetCore

/// Monarch-style merchant rules enhanced with Duet automatic couple splitting.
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
            List {
                Section {
                    Text("Rules automatically categorize and split new expenses (manual or CSV-imported) whenever a merchant matches.")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .listRowBackground(DuetTheme.surface)
                }

                Section("Active Rules (\(model.data.rules.count))") {
                    ForEach(model.data.rules) { rule in
                        HStack(spacing: 12) {
                            if let catId = rule.assignCategoryId {
                                CategoryBadge(category: model.category(for: catId), size: 36)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.name)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                Text("If merchant \(rule.matchType.displayName.lowercased()) \"\(rule.merchantPattern)\"")
                                    .font(.caption2)
                                    .foregroundStyle(DuetTheme.textSecondary)
                            }
                            Spacer()
                            if let mode = rule.assignSplitMode {
                                SplitModeBadge(mode: mode)
                            }
                        }
                        .listRowBackground(DuetTheme.surface)
                        .swipeActions {
                            Button(role: .destructive) {
                                model.deleteRule(id: rule.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(DuetTheme.canvas)
            .navigationTitle("Auto-Split Rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddRule = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(DuetTheme.mint)
                    }
                }
            }
            .sheet(isPresented: $showAddRule) {
                NavigationStack {
                    Form {
                        Section("Condition") {
                            TextField("Rule name (e.g. Trader Joe's Auto 50/50)", text: $ruleName)
                            TextField("Merchant contains... (e.g. trader joe)", text: $pattern)
                            Picker("Match Type", selection: $matchType) {
                                ForEach(RuleMatchType.allCases) { m in
                                    Text(m.displayName).tag(m)
                                }
                            }
                        }

                        Section("Actions") {
                            Picker("Category", selection: $categoryId) {
                                ForEach(model.data.categories.filter { !$0.isIncome }) { cat in
                                    Text("\(cat.emoji) \(cat.name)").tag(cat.id)
                                }
                            }
                            Picker("Auto-Split Mode", selection: $splitMode) {
                                ForEach([SplitMode.even, .incomeProportional, .personal, .treat, .paidForPartner]) { mode in
                                    Text("\(mode.emoji) \(mode.displayName)").tag(mode)
                                }
                            }
                            Toggle("Auto-mark as reviewed", isOn: $autoReview)
                            Toggle("Apply to existing transactions", isOn: $applyRetroactively)
                        }
                    }
                    .navigationTitle("New Rule")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showAddRule = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                let cleanPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !cleanPattern.isEmpty else { return }
                                let rule = TransactionRule(
                                    name: ruleName.isEmpty ? "Auto: \(cleanPattern)" : ruleName,
                                    merchantPattern: cleanPattern,
                                    matchType: matchType,
                                    assignCategoryId: categoryId,
                                    assignSplitMode: splitMode,
                                    autoMarkReviewed: autoReview
                                )
                                model.addRule(rule, applyRetroactively: applyRetroactively)
                                ruleName = ""
                                pattern = ""
                                showAddRule = false
                            }
                            .fontWeight(.bold)
                            .disabled(pattern.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
            }
        }
    }
}
