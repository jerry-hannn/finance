import SwiftUI
import DuetCore

/// Allows couples to inspect and create custom spending categories with SF Symbol icons and default split modes.
struct ManageCategoriesView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var showAddCategory = false

    @State private var name = ""
    @State private var iconName = "tag.fill"
    @State private var colorHex = "#34D399"
    @State private var group: CategoryGroup = .lifestyle
    @State private var defaultSplit: SplitMode = .even
    @State private var monthlyLimitText = "150"

    private let palette = ["#34D399", "#60A5FA", "#A78BFA", "#F87171", "#FBBF24", "#FB923C", "#A3E635"]

    var body: some View {
        List {
            ForEach(CategoryGroup.allCases) { grp in
                let cats = model.data.categories.filter { $0.group == grp }
                if !cats.isEmpty {
                    Section(grp.rawValue) {
                        ForEach(cats) { cat in
                            HStack(spacing: 12) {
                                CategoryBadge(category: cat, size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cat.name)
                                        .font(.subheadline.weight(.medium))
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
                    Image(systemName: "plus")
                        .foregroundStyle(Color.white)
                }
            }
        }
        .sheet(isPresented: $showAddCategory) {
            NavigationStack {
                Form {
                    Section("Category Details") {
                        TextField("Name (e.g. Pets, Concerts)", text: $name)
                        Picker("Group", selection: $group) {
                            ForEach([CategoryGroup.essentials, .lifestyle, .personal, .travel]) { g in
                                Text(g.rawValue).tag(g)
                            }
                        }
                    }

                    Section("Icon") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 10)], spacing: 10) {
                            ForEach(DefaultCategories.availableSymbolIcons, id: \.self) { icon in
                                let selected = iconName == icon
                                Button {
                                    iconName = icon
                                } label: {
                                    Image(systemName: icon)
                                        .font(.subheadline)
                                        .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textSecondary)
                                        .frame(width: 36, height: 36)
                                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? Color.white : DuetTheme.surfaceElevated))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    Section("Defaults") {
                        Picker("Default Split", selection: $defaultSplit) {
                            ForEach([SplitMode.even, .incomeProportional, .personal, .treat]) { m in
                                Text(m.displayName).tag(m)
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
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: colorHex == hex ? 2.5 : 0))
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
                                iconName: iconName,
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
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
    }
}
