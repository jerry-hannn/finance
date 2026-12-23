import SwiftUI
import Charts
import DuetCore

/// Copilot & Monarch-inspired Investment Portfolio view with asset class donut chart,
/// total gain/loss, holdings breakdown, and manual holding entry.
struct InvestmentsView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var showAddHolding = false
    @State private var editingHolding: InvestmentHolding?

    var body: some View {
        let summary = model.portfolioSummary

        ScrollView {
            VStack(spacing: 16) {
                // Hero Portfolio Card
                VStack(alignment: .leading, spacing: 10) {
                    Text("PORTFOLIO VALUE (\(model.activeLens.displayName(for: model.profile).uppercased()))")
                        .font(.caption2.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(DuetTheme.textMuted)

                    Text(model.formatCurrency(summary.totalValue))
                        .font(.system(size: 36, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)

                    HStack(spacing: 8) {
                        Text(model.formatCurrency(summary.unrealizedGain, showSign: true))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(summary.unrealizedGain >= 0 ? DuetTheme.mint : DuetTheme.coral)
                        Text("(\(CurrencyFormatter.formatPercent(summary.unrealizedReturnPercent, showSign: true)))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(summary.unrealizedGain >= 0 ? DuetTheme.mint : DuetTheme.coral)
                        Text("all-time")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .duetCard(glow: DuetTheme.lilac)

                // Asset Class Allocation Donut Chart
                if !summary.allocations.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("ASSET ALLOCATION")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)

                        HStack(spacing: 16) {
                            Chart(summary.allocations) { slice in
                                SectorMark(
                                    angle: .value("Value", NSDecimalNumber(decimal: slice.value).doubleValue),
                                    innerRadius: .ratio(0.62),
                                    angularInset: 2
                                )
                                .foregroundStyle(Color(hex: slice.assetClass.colorHex))
                                .cornerRadius(5)
                            }
                            .frame(width: 130, height: 130)

                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(summary.allocations) { slice in
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(Color(hex: slice.assetClass.colorHex))
                                            .frame(width: 8, height: 8)
                                        Text(slice.assetClass.rawValue)
                                            .font(.caption)
                                            .foregroundStyle(DuetTheme.textSecondary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(CurrencyFormatter.formatPercent(slice.sharePercent, decimals: 0))
                                            .font(.caption.weight(.bold))
                                            .monospacedDigit()
                                            .foregroundStyle(DuetTheme.textPrimary)
                                    }
                                }
                            }
                        }
                    }
                    .duetCard()
                }

                // Holdings List
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("HOLDINGS (\(summary.holdings.count))")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(DuetTheme.textMuted)
                        Spacer()
                        Button("+ Add Holding") {
                            showAddHolding = true
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DuetTheme.mint)
                    }

                    ForEach(summary.holdings) { holding in
                        let isUp = holding.unrealizedGain >= 0
                        Button {
                            editingHolding = holding
                            DuetHaptics.tap()
                        } label: {
                            HStack(spacing: 12) {
                                Text(holding.symbol)
                                    .font(.caption.weight(.black))
                                    .foregroundStyle(Color(hex: holding.assetClass.colorHex))
                                    .frame(width: 52, height: 36)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10)
                                            .fill(Color(hex: holding.assetClass.colorHex).opacity(0.15))
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(holding.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(DuetTheme.textPrimary)
                                        .lineLimit(1)
                                    Text("\(holding.shares) sh @ \(model.formatCurrency(holding.currentPrice))")
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textSecondary)
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(model.formatCurrency(holding.marketValue))
                                        .font(.subheadline.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(DuetTheme.textPrimary)
                                    Text(CurrencyFormatter.formatPercent(holding.unrealizedReturnPercent, showSign: true))
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(isUp ? DuetTheme.mint : DuetTheme.coral)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                model.deleteHolding(id: holding.id)
                            } label: {
                                Label("Delete Holding", systemImage: "trash")
                            }
                        }
                    }
                }
                .duetCard()
            }
            .padding(16)
        }
        .background(DuetTheme.canvas.ignoresSafeArea())
        .navigationTitle("Investments")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddHolding = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(DuetTheme.mint)
                }
            }
        }
        .sheet(isPresented: $showAddHolding) {
            AddHoldingSheet()
                .environment(model)
        }
        .sheet(item: $editingHolding) { holding in
            EditHoldingSheet(holding: holding)
                .environment(model)
        }
    }
}

struct EditHoldingSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let holding: InvestmentHolding
    @State private var sharesText: String
    @State private var costText: String
    @State private var priceText: String

    init(holding: InvestmentHolding) {
        self.holding = holding
        _sharesText = State(initialValue: "\(holding.shares)")
        _costText = State(initialValue: "\(holding.averageCostBasis)")
        _priceText = State(initialValue: "\(holding.currentPrice)")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("\(holding.symbol) — \(holding.name)") {
                    HStack {
                        Text("Shares")
                        Spacer()
                        TextField("0", text: $sharesText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Avg Cost ($)")
                        Spacer()
                        TextField("0", text: $costText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Current Price ($)")
                        Spacer()
                        TextField("0", text: $priceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .navigationTitle("Update \(holding.symbol)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var updated = holding
                        if let s = Decimal(string: sharesText) { updated.shares = max(0, s) }
                        if let c = Decimal(string: costText) { updated.averageCostBasis = max(0, c) }
                        if let p = Decimal(string: priceText) { updated.currentPrice = max(0, p) }
                        updated.lastUpdated = Date()
                        model.updateHolding(updated)
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct AddHoldingSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var accountId = UUID()
    @State private var symbol = ""
    @State private var name = ""
    @State private var assetClass: AssetClass = .usEquity
    @State private var sharesText = ""
    @State private var costText = ""
    @State private var priceText = ""

    private var investmentAccounts: [Account] {
        let filtered = model.data.accounts.filter { $0.type.isInvestmentType }
        return filtered.isEmpty ? model.data.accounts : filtered
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Security / Asset") {
                    Picker("Account", selection: $accountId) {
                        ForEach(investmentAccounts) { acct in
                            Text("\(acct.type.emoji) \(acct.name)").tag(acct.id)
                        }
                    }
                    TextField("Ticker Symbol (e.g. VOO, AAPL, BTC)", text: $symbol)
                    TextField("Name (e.g. Vanguard S&P 500 ETF)", text: $name)
                    Picker("Asset Class", selection: $assetClass) {
                        ForEach(AssetClass.allCases) { ac in
                            Text(ac.rawValue).tag(ac)
                        }
                    }
                }

                Section("Position") {
                    TextField("Shares / Quantity", text: $sharesText).keyboardType(.decimalPad)
                    TextField("Avg Cost Basis ($)", text: $costText).keyboardType(.decimalPad)
                    TextField("Current Price ($)", text: $priceText).keyboardType(.decimalPad)
                }
            }
            .navigationTitle("Add Holding")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard !symbol.isEmpty,
                              let shares = Decimal(string: sharesText),
                              let cost = Decimal(string: costText),
                              let price = Decimal(string: priceText) else { return }
                        let h = InvestmentHolding(
                            accountId: accountId,
                            symbol: symbol,
                            name: name.isEmpty ? symbol.uppercased() : name,
                            assetClass: assetClass,
                            shares: shares,
                            averageCostBasis: cost,
                            currentPrice: price
                        )
                        model.addHolding(h)
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .onAppear {
                if let first = investmentAccounts.first { accountId = first.id }
            }
        }
    }
}
