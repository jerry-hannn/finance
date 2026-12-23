import SwiftUI
import DuetCore

/// Unified planning hub combining Monarch Money's Budgets/Cashflow/Recurring/Goals
/// with Copilot Money's pacing bars and Duet's Yours/Mine/Ours lens.
struct PlanView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var selectedSection: PlanSection = .budgets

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
                VStack(spacing: 16) {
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
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Plan")
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
}
