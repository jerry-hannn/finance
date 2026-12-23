import SwiftUI
import Charts
import DuetCore

/// Wealth & Accounts hub with Net Worth chart, credit utilization monitor,
/// manual account management, investments portfolio, and Plaid-ready sync.
struct AccountsView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(BackendSyncManager.self) private var backendSync

    @State private var showAddAccount = false
    @State private var showBankSync = false
    @State private var showInvestments = false
    @State private var selectedAccount: Account?

    private var visibleAccounts: [Account] {
        model.data.accounts.filter { !$0.isHidden && $0.ownership.matches(lens: model.activeLens) }
    }

    private var cashAccounts: [Account] {
        visibleAccounts.filter { $0.type == .checking || $0.type == .savings || $0.type == .cash }
    }

    private var creditAccounts: [Account] {
        visibleAccounts.filter { $0.type == .creditCard }
    }

    private var investmentAccounts: [Account] {
        visibleAccounts.filter { $0.type.isInvestmentType }
    }

    private var loanAndAssetAccounts: [Account] {
        visibleAccounts.filter { $0.type == .loan || $0.type == .property }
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

                    netWorthHeroCard

                    investmentsTeaserCard

                    if !cashAccounts.isEmpty {
                        accountGroupSection(title: "Cash & Savings", accounts: cashAccounts, tint: DuetTheme.mint)
                    }
                    if !creditAccounts.isEmpty {
                        accountGroupSection(title: "Credit Cards", accounts: creditAccounts, tint: DuetTheme.coral)
                    }
                    if !investmentAccounts.isEmpty {
                        accountGroupSection(title: "Investments & Crypto", accounts: investmentAccounts, tint: DuetTheme.lilac)
                    }
                    if !loanAndAssetAccounts.isEmpty {
                        accountGroupSection(title: "Loans & Property", accounts: loanAndAssetAccounts, tint: DuetTheme.amber)
                    }

                    HStack(spacing: 10) {
                        Button {
                            showAddAccount = true
                        } label: {
                            Label("Add Account", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
                        }

                        Button {
                            showBankSync = true
                        } label: {
                            Label("Import & Sync", systemImage: "arrow.triangle.2.circlepath")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DuetTheme.textPrimary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(DuetTheme.surface)
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                                )
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Wealth")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddAccount = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                    }
                }
            }
        }
        .sheet(isPresented: $showAddAccount) {
            AddAccountSheet()
                .environment(model)
        }
        .sheet(isPresented: $showBankSync) {
            BankSyncSheet()
                .environment(model)
                .environment(backendSync)
        }
        .sheet(isPresented: $showInvestments) {
            NavigationStack {
                InvestmentsView()
                    .environment(model)
            }
        }
        .sheet(item: $selectedAccount) { acct in
            NavigationStack {
                AccountDetailView(accountId: acct.id)
                    .environment(model)
            }
        }
    }

    // MARK: - Net Worth Hero

    private var netWorthHeroCard: some View {
        let nw = model.netWorthSnapshot
        let timeline = model.netWorthTimeline
        let delta = nw.netWorth - (timeline.first?.netWorth ?? nw.netWorth)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel("Net Worth")
                    Text(model.formatWhole(nw.netWorth))
                        .font(.system(size: 34, weight: .bold))
                        .tracking(-0.8)
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(model.formatWhole(delta, showSign: true))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(delta >= 0 ? DuetTheme.mint : DuetTheme.coral)
                    Text("6 months")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textMuted)
                }
            }

            Chart(timeline) { pt in
                AreaMark(
                    x: .value("Date", pt.date),
                    y: .value("Net Worth", NSDecimalNumber(decimal: pt.netWorth).doubleValue)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.white.opacity(0.14), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("Date", pt.date),
                    y: .value("Net Worth", NSDecimalNumber(decimal: pt.netWorth).doubleValue)
                )
                .foregroundStyle(Color.white.opacity(0.9))
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                        .foregroundStyle(DuetTheme.textMuted)
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 112)

            HStack(spacing: 0) {
                statColumn(label: "Assets", value: model.formatWhole(nw.totalAssets), color: DuetTheme.textPrimary)
                Divider().frame(height: 26).overlay(DuetTheme.separator)
                statColumn(label: "Liabilities", value: model.formatWhole(nw.totalLiabilities), color: DuetTheme.coral)
                Divider().frame(height: 26).overlay(DuetTheme.separator)
                statColumn(
                    label: "Credit Util.",
                    value: CurrencyFormatter.formatPercent(nw.overallCreditUtilization * 100, decimals: 0),
                    color: nw.overallCreditUtilization < 0.30 ? DuetTheme.mint : DuetTheme.amber
                )
            }
        }
        .duetCard()
    }

    private func statColumn(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    // MARK: - Investments Portfolio Teaser

    private var investmentsTeaserCard: some View {
        let port = model.portfolioSummary
        return Button {
            showInvestments = true
            DuetHaptics.tap()
        } label: {
            HStack(spacing: 12) {
                SymbolBadge(systemName: "chart.line.uptrend.xyaxis", tint: DuetTheme.lilac, size: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Investments & Holdings")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("\(port.holdings.count) holdings · \(CurrencyFormatter.formatPercent(port.unrealizedReturnPercent, showSign: true)) return")
                        .font(.caption)
                        .foregroundStyle(port.unrealizedGain >= 0 ? DuetTheme.mint : DuetTheme.coral)
                }

                Spacer()

                HStack(spacing: 6) {
                    Text(model.formatWhole(port.totalValue))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DuetTheme.textMuted)
                }
            }
            .duetCard(padding: 14)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Grouped Accounts

    private func accountGroupSection(title: String, accounts: [Account], tint: Color) -> some View {
        let groupTotal = accounts.reduce(Decimal(0)) { $0 + $1.balance }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(title)
                Spacer()
                Text(model.formatWhole(groupTotal))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            ForEach(Array(accounts.enumerated()), id: \.element.id) { idx, acct in
                if idx > 0 {
                    Divider().overlay(DuetTheme.separator)
                }
                Button {
                    selectedAccount = acct
                } label: {
                    HStack(spacing: 12) {
                        SymbolBadge(systemName: acct.type.iconName, tint: tint, size: 36)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(acct.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                if let mask = acct.mask, !mask.isEmpty {
                                    Text("••\(mask)")
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textMuted)
                                }
                            }
                            Text("\(acct.institution) · \(acct.ownership.displayName(for: model.profile))")
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textSecondary)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(model.formatCurrency(acct.balance))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(acct.type.isLiability ? DuetTheme.coral : DuetTheme.textPrimary)
                            if let util = acct.creditUtilization {
                                Text("\(Int(util * 100))% utilized")
                                    .font(.caption2)
                                    .foregroundStyle(util < 0.30 ? DuetTheme.textMuted : DuetTheme.amber)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
        .duetCard(padding: 15)
    }
}
