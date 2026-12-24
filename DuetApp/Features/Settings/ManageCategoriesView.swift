import SwiftUI
import DuetCore

/// Matte-obsidian categories manager allowing couples to inspect and create custom categories with SF Symbols.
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
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                ForEach(CategoryGroup.allCases) { grp in
                    let cats = model.data.categories.filter { $0.group == grp }
                    if !cats.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel(grp.rawValue)

                            ForEach(Array(cats.enumerated()), id: \.element.id) { idx, cat in
                                if idx > 0 { Divider().overlay(DuetTheme.separator) }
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
                            }
                        }
                        .duetCard()
                    }
                }
            }
            .padding(16)
        }
        .background(DuetTheme.canvas.ignoresSafeArea())
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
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
            addCategorySheet
        }
    }

    private var addCategorySheet: some View {
        let canCreate = !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Category Details")

                        DuetLabeledField(
                            label: "Category Name",
                            placeholder: "e.g. Pets, Concerts, Boba",
                            text: $name
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("GROUP")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            Picker("Group", selection: $group) {
                                ForEach([CategoryGroup.essentials, .lifestyle, .personal, .travel]) { g in
                                    Text(g.rawValue).tag(g)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Icon & Accent")

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 10)], spacing: 10) {
                            ForEach(DefaultCategories.availableSymbolIcons, id: \.self) { icon in
                                let selected = iconName == icon
                                Button {
                                    iconName = icon
                                    DuetHaptics.tap()
                                } label: {
                                    Image(systemName: icon)
                                        .font(.subheadline)
                                        .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textSecondary)
                                        .frame(width: 38, height: 38)
                                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Color.white : DuetTheme.surfaceElevated))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Divider().overlay(DuetTheme.separator)

                        HStack(spacing: 12) {
                            ForEach(palette, id: \.self) { hex in
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: colorHex == hex ? 2.5 : 0))
                                    .onTapGesture {
                                        colorHex = hex
                                        DuetHaptics.tap()
                                    }
                            }
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Defaults")

                        VStack(alignment: .leading, spacing: 6) {
                            Text("DEFAULT SPLIT MODE")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            HStack {
                                Picker("Default Split", selection: $defaultSplit) {
                                    ForEach([SplitMode.even, .incomeProportional, .personal, .treat]) { m in
                                        Text(m.displayName).tag(m)
                                    }
                                }
                                .tint(DuetTheme.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }

                        DuetCurrencyField(
                            label: "Monthly Budget (Optional)",
                            placeholder: "150",
                            text: $monthlyLimitText
                        )
                    }
                    .duetCard()

                    Button {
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
                        if let lim = Decimal(string: monthlyLimitText.replacingOccurrences(of: ",", with: "")), lim > 0 {
                            model.upsertBudget(BudgetItem(categoryId: cat.id, monthlyLimit: lim))
                        }
                        name = ""
                        DuetHaptics.success()
                        showAddCategory = false
                    } label: {
                        Text("Create Category")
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
            .navigationTitle("New Category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showAddCategory = false } }
            }
        }
    }
}
