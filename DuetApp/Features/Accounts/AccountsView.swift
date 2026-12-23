import SwiftUI
import Charts
import DuetCore

/// Monarch & Copilot-inspired Wealth / Accounts hub with Net Worth chart,
/// credit utilization monitor, manual account management, investments portfolio, and Plaid-ready sync.
struct AccountsView: View {
    @Environment(DuetAppModel.self) private var model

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
                VStack(spacing: 16) {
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
                        accountGroupSection(title: "CASH & HYSA", accounts: cashAccounts, tint: DuetTheme.mint)
                    }
                    if !creditAccounts.isEmpty {
                        accountGroupSection(title: "CREDIT CARDS", accounts: creditAccounts, tint: DuetTheme.coral)
                    }
                    if !investmentAccounts.isEmpty {
                        accountGroupSection(title: "INVESTMENTS & CRYPTO", accounts: investmentAccounts, tint: DuetTheme.lilac)
                    }
                    if !loanAndAssetAccounts.isEmpty {
                        accountGroupSection(title: "LOANS & PROPERTY", accounts: loanAndAssetAccounts, tint: DuetTheme.amber)
                    }

                    // Manual & Plaid-ready actions
                    HStack(spacing: 12) {
                        Button {
                            showAddAccount = true
                        } label: {
                            Label("Add Manual Account", systemImage: "plus.circle.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(DuetTheme.canvas)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 14).fill(DuetTheme.mint))
                        }

                        Button {
                            showBankSync = true
                        } label: {
                            Label("Bank Sync", systemImage: "link.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.cyan)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .background(
                                    RoundedRectangle(cornerRadius: 14)
                                        .fill(DuetTheme.cyan.opacity(0.14))
                                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DuetTheme.cyan.opacity(0.3), lineWidth: 1))
                                )
                        }
                    }
                }
                .padding(.horizontal, 16)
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
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(DuetTheme.mint)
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
                    Text("NET WORTH")
                        .font(.caption2.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(DuetTheme.textMuted)
                    Text(model.formatWhole(nw.netWorth))
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(model.formatWhole(delta, showSign: true))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(delta >= 0 ? DuetTheme.mint : DuetTheme.coral)
                    Text("past 6 months")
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
                        colors: [DuetTheme.mint.opacity(0.28), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("Date", pt.date),
                    y: .value("Net Worth", NSDecimalNumber(decimal: pt.netWorth).doubleValue)
                )
                .foregroundStyle(DuetTheme.partnerGradient)
                .lineStyle(StrokeStyle(lineWidth: 2.8, lineCap: .round))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { val in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                        .foregroundStyle(DuetTheme.textMuted)
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 120)

            HStack(spacing: 12) {
                statBox(label: "Assets", value: model.formatWhole(nw.totalAssets), color: DuetTheme.mint)
                statBox(label: "Liabilities", value: model.formatWhole(nw.totalLiabilities), color: DuetTheme.coral)
                statBox(
                    label: "Credit Util.",
                    value: CurrencyFormatter.formatPercent(nw.overallCreditUtilization * 100, decimals: 0),
                    color: nw.overallCreditUtilization < 0.30 ? DuetTheme.cyan : DuetTheme.amber
                )
            }
        }
        .duetCard(glow: DuetTheme.mint)
    }

    private func statBox(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(DuetTheme.textMuted)
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(DuetTheme.surfaceElevated))
    }

    // MARK: - Investments Portfolio Teaser

    private var investmentsTeaserCard: some View {
        let port = model.portfolioSummary
        return Button {
            showInvestments = true
            DuetHaptics.tap()
        } label: {
            HStack(spacing: 14) {
                Text("📈")
                    .font(.title2)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(DuetTheme.lilac.opacity(0.18)))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Investments & Holdings")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("\(port.holdings.count) holdings • \(CurrencyFormatter.formatPercent(port.unrealizedReturnPercent, showSign: true)) total return")
                        .font(.caption)
                        .foregroundStyle(port.unrealizedGain >= 0 ? DuetTheme.mint : DuetTheme.coral)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(model.formatWhole(port.totalValue))
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(DuetTheme.textMuted)
                }
            }
            .duetCard(glow: DuetTheme.lilac, padding: 14)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Grouped Accounts

    private func accountGroupSection(title: String, accounts: [Account], tint: Color) -> some View {
        let groupTotal = accounts.reduce(Decimal(0)) { $0 + $1.balance }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(DuetTheme.textMuted)
                Spacer()
                Text(model.formatWhole(groupTotal))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }

            ForEach(accounts) { acct in
                Button {
                    selectedAccount = acct
                } label: {
                    HStack(spacing: 12) {
                        Text(acct.type.emoji)
                            .font(.title3)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(tint.opacity(0.15)))

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(acct.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(DuetTheme.textPrimary)
                                if let mask = acct.mask, !mask.isEmpty {
                                    Text("••\(mask)")
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textMuted)
                                }
                            }
                            HStack(spacing: 6) {
                                Text(acct.institution)
                                    .font(.caption2)
                                    .foregroundStyle(DuetTheme.textSecondary)
                                Text("•").foregroundStyle(DuetTheme.textMuted)
                                Text(acct.ownership.displayName(for: model.profile))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(DuetTheme.cyan)
                            }
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(model.formatCurrency(acct.balance))
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(acct.type.isLiability ? DuetTheme.coral : DuetTheme.textPrimary)
                            if let util = acct.creditUtilization {
                                Text("\(Int(util * 100))% used")
                                    .font(.caption2)
                                    .foregroundStyle(util < 0.30 ? DuetTheme.mint : DuetTheme.amber)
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
