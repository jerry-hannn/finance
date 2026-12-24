import SwiftUI
import Charts
import DuetCore

/// Investment Portfolio view with asset class donut chart, total gain/loss,
/// holdings breakdown, and manual holding entry/editing.
struct InvestmentsView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var showAddHolding = false
    @State private var editingHolding: InvestmentHolding?

    var body: some View {
        let summary = model.portfolioSummary

        ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Portfolio · \(model.activeLens.displayName(for: model.profile))")

                    Text(model.formatCurrency(summary.totalValue))
                        .font(.system(size: 34, weight: .bold))
                        .tracking(-0.7)
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)

                    HStack(spacing: 6) {
                        Text(model.formatCurrency(summary.unrealizedGain, showSign: true))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(summary.unrealizedGain >= 0 ? DuetTheme.mint : DuetTheme.coral)
                        Text("(\(CurrencyFormatter.formatPercent(summary.unrealizedReturnPercent, showSign: true)))")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(summary.unrealizedGain >= 0 ? DuetTheme.mint : DuetTheme.coral)
                        Text("all-time")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .duetCard()

                if !summary.allocations.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Asset Allocation")

                        HStack(spacing: 18) {
                            Chart(summary.allocations) { slice in
                                SectorMark(
                                    angle: .value("Value", NSDecimalNumber(decimal: slice.value).doubleValue),
                                    innerRadius: .ratio(0.66),
                                    angularInset: 1.5
                                )
                                .foregroundStyle(Color(hex: slice.assetClass.colorHex))
                                .cornerRadius(3)
                            }
                            .frame(width: 122, height: 122)

                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(summary.allocations) { slice in
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(Color(hex: slice.assetClass.colorHex))
                                            .frame(width: 7, height: 7)
                                        Text(slice.assetClass.rawValue)
                                            .font(.caption)
                                            .foregroundStyle(DuetTheme.textSecondary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(CurrencyFormatter.formatPercent(slice.sharePercent, decimals: 0))
                                            .font(.caption.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(DuetTheme.textPrimary)
                                    }
                                }
                            }
                        }
                    }
                    .duetCard()
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionLabel("Holdings (\(summary.holdings.count))")
                        Spacer()
                        Button("Add Holding") {
                            showAddHolding = true
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DuetTheme.textSecondary)
                    }

                    ForEach(Array(summary.holdings.enumerated()), id: \.element.id) { idx, holding in
                        if idx > 0 {
                            Divider().overlay(DuetTheme.separator)
                        }
                        let isUp = holding.unrealizedGain >= 0
                        Button {
                            editingHolding = holding
                            DuetHaptics.tap()
                        } label: {
                            HStack(spacing: 12) {
                                Text(holding.symbol)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color(hex: holding.assetClass.colorHex))
                                    .frame(width: 52, height: 34)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(Color(hex: holding.assetClass.colorHex).opacity(0.12))
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(holding.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(DuetTheme.textPrimary)
                                        .lineLimit(1)
                                    Text("\(holding.shares.formatted()) sh @ \(model.formatCurrency(holding.currentPrice))")
                                        .font(.caption2)
                                        .foregroundStyle(DuetTheme.textSecondary)
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(model.formatCurrency(holding.marketValue))
                                        .font(.subheadline.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(DuetTheme.textPrimary)
                                    if holding.assetClass == .cash {
                                        Text("Cash")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(DuetTheme.textMuted)
                                    } else if !holding.hasCostBasis {
                                        Text("Basis N/A")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(DuetTheme.textMuted)
                                    } else {
                                        Text(CurrencyFormatter.formatPercent(holding.unrealizedReturnPercent, showSign: true))
                                            .font(.caption2.weight(.medium))
                                            .monospacedDigit()
                                            .foregroundStyle(isUp ? DuetTheme.mint : DuetTheme.coral)
                                    }
                                }
                            }
                            .padding(.vertical, 3)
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
                    Image(systemName: "plus")
                        .foregroundStyle(Color.white)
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
        _costText = State(initialValue: holding.hasCostBasis ? "\(holding.averageCostBasis)" : "")
        _priceText = State(initialValue: "\(holding.currentPrice)")
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            Text(holding.symbol)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color(hex: holding.assetClass.colorHex))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color(hex: holding.assetClass.colorHex).opacity(0.14))
                                )
                            Text(holding.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                                .lineLimit(1)
                        }

                        Divider().overlay(DuetTheme.separator)

                        DuetCurrencyField(label: "Shares / Quantity", prefix: "", placeholder: "0", text: $sharesText)
                        DuetCurrencyField(
                            label: "Average Cost Basis (Per Share)",
                            placeholder: holding.hasCostBasis ? "0.00" : "Not reported by bank — enter to track P/L",
                            text: $costText,
                            helper: holding.hasCostBasis ? nil : "Workplace 401(k) plans often omit cost basis via Plaid. Enter your average cost per share once and Duet will preserve it across future syncs."
                        )
                        DuetCurrencyField(label: "Current Market Price", placeholder: "0.00", text: $priceText)
                    }
                    .duetCard()

                    Button {
                        var updated = holding
                        if let s = Decimal(string: sharesText.replacingOccurrences(of: ",", with: "")) {
                            updated.shares = max(0, s)
                        }
                        let trimmedCost = costText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmedCost.isEmpty, let c = Decimal(string: trimmedCost), c > 0 {
                            updated.averageCostBasis = c
                            updated.hasCostBasis = true
                        } else if trimmedCost.isEmpty {
                            updated.hasCostBasis = false
                        }
                        if let p = Decimal(string: priceText.replacingOccurrences(of: ",", with: "")) {
                            updated.currentPrice = max(0, p)
                        }
                        updated.lastUpdated = Date()
                        model.updateHolding(updated)
                        DuetHaptics.success()
                        dismiss()
                    } label: {
                        Text("Save Position")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                    }
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Update \(holding.symbol)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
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

    private var canAdd: Bool {
        !symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && Decimal(string: sharesText) != nil
            && Decimal(string: costText) != nil
            && Decimal(string: priceText) != nil
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Security")

                        if !investmentAccounts.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("ACCOUNT")
                                    .font(.system(size: 11, weight: .semibold))
                                    .tracking(0.6)
                                    .foregroundStyle(DuetTheme.textMuted)
                                HStack {
                                    Picker("Account", selection: $accountId) {
                                        ForEach(investmentAccounts) { acct in
                                            Text(acct.name).tag(acct.id)
                                        }
                                    }
                                    .tint(DuetTheme.textPrimary)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                            }
                        }

                        DuetLabeledField(
                            label: "Ticker Symbol",
                            placeholder: "e.g. VOO, FSKAX, AAPL, BTC",
                            text: $symbol,
                            disableAutocap: true
                        )

                        DuetLabeledField(
                            label: "Security Name",
                            placeholder: "e.g. Vanguard S&P 500 ETF",
                            text: $name
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("ASSET CLASS")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            HStack {
                                Picker("Asset Class", selection: $assetClass) {
                                    ForEach(AssetClass.allCases) { ac in
                                        Text(ac.rawValue).tag(ac)
                                    }
                                }
                                .tint(DuetTheme.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Position")
                        DuetCurrencyField(label: "Shares / Quantity", prefix: "", placeholder: "10", text: $sharesText)
                        DuetCurrencyField(label: "Average Cost Basis", placeholder: "450.00", text: $costText)
                        DuetCurrencyField(label: "Current Price", placeholder: "525.00", text: $priceText)
                    }
                    .duetCard()

                    Button {
                        guard let shares = Decimal(string: sharesText),
                              let cost = Decimal(string: costText),
                              let price = Decimal(string: priceText) else { return }
                        let cleanSym = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                        let h = InvestmentHolding(
                            accountId: accountId,
                            symbol: cleanSym,
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? cleanSym : name.trimmingCharacters(in: .whitespacesAndNewlines),
                            assetClass: assetClass,
                            shares: shares,
                            averageCostBasis: cost,
                            currentPrice: price
                        )
                        model.addHolding(h)
                        DuetHaptics.success()
                        dismiss()
                    } label: {
                        Text("Add Holding")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(canAdd ? Color.white : Color.white.opacity(0.3))
                            )
                    }
                    .disabled(!canAdd)
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Add Holding")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear {
                if let first = investmentAccounts.first { accountId = first.id }
            }
        }
    }
}
