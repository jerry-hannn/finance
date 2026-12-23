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
                    Label("Pulse", systemImage: "sparkles")
                }
                .tag(DuetTab.home)

                SplitHubView(onOpenAddExpense: { showAddTransaction = true })
                    .tabItem {
                        Label("Split", systemImage: "arrow.left.arrow.right.circle.fill")
                    }
                    .tag(DuetTab.split)

                TransactionsView(onOpenAddExpense: { showAddTransaction = true })
                    .tabItem {
                        Label("Activity", systemImage: "list.bullet.rectangle.portrait.fill")
                    }
                    .badge(model.unreviewedTransactions.count)
                    .tag(DuetTab.transactions)

                PlanView()
                    .tabItem {
                        Label("Plan", systemImage: "chart.pie.fill")
                    }
                    .tag(DuetTab.plan)

                AccountsView()
                    .tabItem {
                        Label("Wealth", systemImage: "building.columns.fill")
                    }
                    .tag(DuetTab.accounts)
            }
            .tint(DuetTheme.mint)

            if let toast = model.lastToastMessage {
                Text(toast)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DuetTheme.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(DuetTheme.mint))
                    .shadow(color: DuetTheme.mint.opacity(0.35), radius: 12, y: 4)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                            withAnimation {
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
