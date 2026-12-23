import SwiftUI
import DuetCore

/// Allows couples to inspect and create custom emoji spending categories with default split modes.
struct ManageCategoriesView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var showAddCategory = false

    @State private var name = ""
    @State private var emoji = "🐶"
    @State private var colorHex = "#34F5C5"
    @State private var group: CategoryGroup = .lifestyle
    @State private var defaultSplit: SplitMode = .even
    @State private var monthlyLimitText = "150"

    private let palette = ["#34F5C5", "#4CC9F0", "#B58CFF", "#FF6B8B", "#FFD166", "#FB923C", "#A3E635"]

    var body: some View {
        List {
            ForEach(CategoryGroup.allCases) { grp in
                let cats = model.data.categories.filter { $0.group == grp }
                if !cats.isEmpty {
                    Section(grp.rawValue) {
                        ForEach(cats) { cat in
                            HStack(spacing: 12) {
                                CategoryBadge(category: cat, size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cat.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(DuetTheme.textPrimary)
                                    if let def = cat.defaultSplitMode {
                                        Text("Default: \(def.displayName)")
                                            .font(.caption2)
                                            .foregroundStyle(DuetTheme.textSecondary)
                                    }
                                }
                                Spacer()
                                if let def = cat.defaultSplitMode {
                                    SplitModeBadge(mode: def)
                                }
                            }
                            .listRowBackground(DuetTheme.surface)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(DuetTheme.canvas)
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddCategory = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(DuetTheme.mint)
                }
            }
        }
        .sheet(isPresented: $showAddCategory) {
            NavigationStack {
                Form {
                    Section("Category Identity") {
                        TextField("Name (e.g. Dog & Vet, Concerts)", text: $name)
                        TextField("Emoji", text: $emoji)
                        Picker("Group", selection: $group) {
                            ForEach([CategoryGroup.essentials, .lifestyle, .personal, .travel]) { g in
                                Text(g.rawValue).tag(g)
                            }
                        }
                    }

                    Section("Couple Defaults") {
                        Picker("Default Split", selection: $defaultSplit) {
                            ForEach([SplitMode.even, .incomeProportional, .personal, .treat]) { m in
                                Text("\(m.emoji) \(m.displayName)").tag(m)
                            }
                        }
                        HStack {
                            Text("Monthly Budget $")
                            TextField("150", text: $monthlyLimitText)
                                .keyboardType(.decimalPad)
                        }
                    }

                    Section("Color") {
                        HStack(spacing: 12) {
                            ForEach(palette, id: \.self) { hex in
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 28, height: 28)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: colorHex == hex ? 3 : 0))
                                    .onTapGesture { colorHex = hex }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .navigationTitle("New Category")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showAddCategory = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create") {
                            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            let cat = FinanceCategory(
                                name: clean,
                                emoji: emoji.isEmpty ? "✨" : emoji,
                                colorHex: colorHex,
                                group: group,
                                defaultSplitMode: defaultSplit
                            )
                            model.addCategory(cat)
                            if let lim = Decimal(string: monthlyLimitText), lim > 0 {
                                model.upsertBudget(BudgetItem(categoryId: cat.id, monthlyLimit: lim))
                            }
                            name = ""
                            DuetHaptics.success()
                            showAddCategory = false
                        }
                        .fontWeight(.bold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
    }
}
