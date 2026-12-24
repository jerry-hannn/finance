import SwiftUI
import DuetCore

/// Unified planning hub hosting Budgets, Cashflow, Recurring, and Goals.
struct PlanView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var selectedSection: PlanSection = .budgets
    @State private var showBudgetEditor = false

    enum PlanSection: String, CaseIterable, Identifiable {
        case budgets = "Budgets"
        case cashflow = "Cashflow"
        case recurring = "Recurring"
        case goals = "Goals"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    HStack {
                        LensSwitcherPill(
                            lens: Binding(get: { model.activeLens }, set: { model.activeLens = $0 }),
                            profile: model.profile
                        )
                        Spacer()
                    }

                    if selectedSection == .budgets || selectedSection == .cashflow {
                        MonthNavigatorBar(
                            month: Binding(get: { model.selectedMonth }, set: { model.selectedMonth = $0 })
                        )
                    }

                    Picker("Plan Section", selection: $selectedSection) {
                        ForEach(PlanSection.allCases) { sec in
                            Text(sec.rawValue).tag(sec)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch selectedSection {
                    case .budgets:
                        BudgetsSectionView()
                    case .cashflow:
                        CashflowSectionView()
                    case .recurring:
                        RecurringSectionView()
                    case .goals:
                        GoalsSectionView()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Plan")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                if selectedSection == .budgets {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Edit Budget") {
                            showBudgetEditor = true
                            DuetHaptics.tap()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.white)
                    }
                }
            }
            .sheet(isPresented: $showBudgetEditor) {
                BulkBudgetEditorSheet()
                    .environment(model)
            }
        }
    }
}
