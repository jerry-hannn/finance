import SwiftUI
import DuetCore

@main
struct DuetApp: App {
    @State private var model = DuetAppModel()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(model)
                .preferredColorScheme(.dark)
        }
    }
}

enum DuetTab: Int, CaseIterable, Hashable {
    case home
    case split
    case transactions
    case plan
    case accounts
}

struct RootTabView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var selectedTab: DuetTab = .home
    @State private var showAddTransaction = false
    @State private var showMoneyDate = false
    @State private var showSettings = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                DashboardView(
                    onOpenAddExpense: { showAddTransaction = true },
                    onOpenMoneyDate: { showMoneyDate = true },
                    onOpenSettings: { showSettings = true },
                    onJumpToTab: { selectedTab = $0 }
                )
                .tabItem {
                    Label("Overview", systemImage: "rectangle.grid.2x2")
                }
                .tag(DuetTab.home)

                SplitHubView(onOpenAddExpense: { showAddTransaction = true })
                    .tabItem {
                        Label("Split", systemImage: "arrow.left.arrow.right")
                    }
                    .tag(DuetTab.split)

                TransactionsView(onOpenAddExpense: { showAddTransaction = true })
                    .tabItem {
                        Label("Activity", systemImage: "list.bullet")
                    }
                    .badge(model.unreviewedTransactions.count)
                    .tag(DuetTab.transactions)

                PlanView()
                    .tabItem {
                        Label("Plan", systemImage: "chart.bar")
                    }
                    .tag(DuetTab.plan)

                AccountsView()
                    .tabItem {
                        Label("Wealth", systemImage: "building.columns")
                    }
                    .tag(DuetTab.accounts)
            }
            .tint(Color.white)

            if let toast = model.lastToastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.mint)
                    Text(toast)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(DuetTheme.surfaceElevated)
                        .overlay(Capsule().strokeBorder(DuetTheme.borderHighlight, lineWidth: 0.75))
                )
                .shadow(color: Color.black.opacity(0.45), radius: 14, y: 6)
                .padding(.bottom, 64)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            if model.lastToastMessage == toast {
                                model.lastToastMessage = nil
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showAddTransaction) {
            AddTransactionSheet()
                .environment(model)
        }
        .fullScreenCover(isPresented: $showMoneyDate) {
            MoneyDateView()
                .environment(model)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environment(model)
        }
        .fullScreenCover(isPresented: Binding(
            get: { !model.profile.hasCompletedOnboarding },
            set: { _ in }
        )) {
            OnboardingView()
                .environment(model)
        }
    }
}
