import SwiftUI
import DuetCore

/// Recurring bills & subscriptions tracker with annualized subscription audit and one-tap "Log Paid".
struct RecurringSectionView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var showAddRecurring = false

    var body: some View {
        let summary = model.recurringSummary
        let sorted = model.data.recurringItems.sorted(by: { $0.nextDueDate < $1.nextDueDate })

        VStack(spacing: 14) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel("Monthly Fixed")
                    Text(model.formatWhole(summary.totalMonthlyFixed))
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("\(summary.dueSoonCount) due within 7 days")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .duetCard(padding: 14)

                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel("Subscriptions")
                    Text("\(model.formatWhole(summary.totalMonthlySubscriptions))/mo")
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("\(model.formatWhole(summary.totalAnnualSubscriptions))/yr annualized")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .duetCard(padding: 14)
            }

            Button {
                showAddRecurring = true
            } label: {
                Label("Add Recurring Bill", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DuetTheme.canvas)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
            }

            VStack(spacing: 0) {
                ForEach(Array(sorted.enumerated()), id: \.element.id) { idx, item in
                    if idx > 0 {
                        Divider().overlay(DuetTheme.separator).padding(.leading, 62)
                    }
                    let payer = model.profile.partner(for: item.paidBy)
                    HStack(spacing: 12) {
                        SymbolBadge(systemName: item.iconName, tint: DuetTheme.textSecondary, size: 38)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("\(item.frequency.displayName) · Due \(item.nextDueDate.formatted(.dateTime.month(.abbreviated).day()))")
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textSecondary)
                            HStack(spacing: 6) {
                                Text(payer.name)
                                    .font(.caption2)
                                    .foregroundStyle(DuetTheme.textMuted)
                                SplitModeBadge(mode: item.split.mode)
                            }
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 6) {
                            Text(model.formatCurrency(item.amount))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(DuetTheme.textPrimary)
                            Button("Log Paid") {
                                model.logRecurringPayment(id: item.id)
                                DuetHaptics.success()
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(DuetTheme.surfaceElevated))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .contextMenu {
                        Button(role: .destructive) {
                            model.deleteRecurring(id: item.id)
                        } label: {
                            Label("Delete Recurring", systemImage: "trash")
                        }
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                    .fill(DuetTheme.surface)
                    .overlay(RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
            )
        }
        .sheet(isPresented: $showAddRecurring) {
            AddRecurringSheet()
                .environment(model)
        }
    }
}

struct AddRecurringSheet: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var iconName = "repeat"
    @State private var amountText = ""
    @State private var frequency: RecurrenceFrequency = .monthly
    @State private var nextDueDate = Date()
    @State private var categoryId = DefaultCategories.subscriptionsId
    @State private var accountId = UUID()
    @State private var paidBy: PartnerRole = .partnerA
    @State private var splitMode: SplitMode = .even
    @State private var isSubscription = true

    private let iconOptions = ["repeat", "house.fill", "bolt.fill", "headphones", "tv", "icloud.fill", "figure.run", "wifi", "car.fill", "creditcard"]

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (Decimal(string: amountText.replacingOccurrences(of: ",", with: "")) ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Bill or Subscription")

                        DuetLabeledField(
                            label: "Name",
                            placeholder: "e.g. Spotify Duo, Rent, ConEd",
                            text: $name
                        )

                        DuetCurrencyField(
                            label: "Amount",
                            placeholder: "0.00",
                            text: $amountText
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("FREQUENCY")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            HStack {
                                Picker("Frequency", selection: $frequency) {
                                    ForEach(RecurrenceFrequency.allCases) { f in
                                        Text(f.displayName).tag(f)
                                    }
                                }
                                .tint(DuetTheme.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }

                        DatePicker("Next Due Date", selection: $nextDueDate, displayedComponents: .date)
                            .font(.subheadline)
                            .foregroundStyle(DuetTheme.textPrimary)
                            .tint(DuetTheme.mint)

                        Toggle("Track as Subscription", isOn: $isSubscription)
                            .font(.subheadline)
                            .foregroundStyle(DuetTheme.textPrimary)
                            .tint(DuetTheme.mint)
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Icon")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(iconOptions, id: \.self) { icon in
                                    let selected = iconName == icon
                                    Button {
                                        iconName = icon
                                        DuetHaptics.tap()
                                    } label: {
                                        Image(systemName: icon)
                                            .font(.subheadline)
                                            .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textSecondary)
                                            .frame(width: 38, height: 38)
                                            .background(Circle().fill(selected ? Color.white : DuetTheme.surfaceElevated))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .duetCard()

                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Account & Couple Split")

                        VStack(alignment: .leading, spacing: 6) {
                            Text("PAID BY")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            Picker("Paid By", selection: $paidBy) {
                                Text(model.profile.partnerA.name).tag(PartnerRole.partnerA)
                                Text(model.profile.partnerB.name).tag(PartnerRole.partnerB)
                            }
                            .pickerStyle(.segmented)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("SPLIT MODE")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(DuetTheme.textMuted)
                            HStack {
                                Picker("Split Mode", selection: $splitMode) {
                                    ForEach([SplitMode.even, .incomeProportional, .personal, .treat, .paidForPartner]) { mode in
                                        Text(mode.displayName).tag(mode)
                                    }
                                }
                                .tint(DuetTheme.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                        }

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("CATEGORY")
                                    .font(.system(size: 11, weight: .semibold))
                                    .tracking(0.6)
                                    .foregroundStyle(DuetTheme.textMuted)
                                HStack {
                                    Picker("Category", selection: $categoryId) {
                                        ForEach(model.data.categories.filter { !$0.isIncome }) { c in
                                            Text(c.name).tag(c.id)
                                        }
                                    }
                                    .tint(DuetTheme.textPrimary)
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                            }

                            if !model.data.accounts.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("ACCOUNT")
                                        .font(.system(size: 11, weight: .semibold))
                                        .tracking(0.6)
                                        .foregroundStyle(DuetTheme.textMuted)
                                    HStack {
                                        Picker("Account", selection: $accountId) {
                                            ForEach(model.data.accounts) { a in
                                                Text(a.name).tag(a.id)
                                            }
                                        }
                                        .tint(DuetTheme.textPrimary)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(DuetTheme.surfaceElevated))
                                }
                            }
                        }
                    }
                    .duetCard()

                    Button {
                        guard let amt = Decimal(string: amountText.replacingOccurrences(of: ",", with: "")), amt > 0 else { return }
                        let item = RecurringItem(
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            iconName: iconName,
                            amount: amt,
                            frequency: frequency,
                            nextDueDate: nextDueDate,
                            categoryId: categoryId,
                            accountId: accountId,
                            paidBy: paidBy,
                            split: SplitConfiguration(mode: splitMode),
                            isSubscription: isSubscription
                        )
                        model.addRecurring(item)
                        DuetHaptics.success()
                        dismiss()
                    } label: {
                        Text("Save Recurring Bill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(canSave ? Color.white : Color.white.opacity(0.3))
                            )
                    }
                    .disabled(!canSave)
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Add Recurring")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear {
                paidBy = model.profile.activeUserRole
                if let first = model.data.accounts.first { accountId = first.id }
            }
        }
    }
}
