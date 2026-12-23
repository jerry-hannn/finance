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

    var body: some View {
        NavigationStack {
            Form {
                Section("Bill or Subscription") {
                    TextField("Name (e.g. Spotify Duo, Rent)", text: $name)
                    TextField("Amount ($)", text: $amountText)
                        .keyboardType(.decimalPad)
                    Picker("Frequency", selection: $frequency) {
                        ForEach(RecurrenceFrequency.allCases) { f in
                            Text(f.displayName).tag(f)
                        }
                    }
                    DatePicker("Next Due Date", selection: $nextDueDate, displayedComponents: .date)
                    Toggle("Track as Subscription", isOn: $isSubscription)
                }

                Section("Icon") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(iconOptions, id: \.self) { icon in
                                let selected = iconName == icon
                                Button {
                                    iconName = icon
                                } label: {
                                    Image(systemName: icon)
                                        .font(.subheadline)
                                        .foregroundStyle(selected ? DuetTheme.canvas : DuetTheme.textSecondary)
                                        .frame(width: 36, height: 36)
                                        .background(Circle().fill(selected ? Color.white : DuetTheme.surfaceElevated))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Account & Couple Split") {
                    Picker("Category", selection: $categoryId) {
                        ForEach(model.data.categories.filter { !$0.isIncome }) { c in
                            Text(c.name).tag(c.id)
                        }
                    }
                    Picker("Account", selection: $accountId) {
                        ForEach(model.data.accounts) { a in
                            Text(a.name).tag(a.id)
                        }
                    }
                    Picker("Paid By", selection: $paidBy) {
                        Text(model.profile.partnerA.name).tag(PartnerRole.partnerA)
                        Text(model.profile.partnerB.name).tag(PartnerRole.partnerB)
                    }
                    Picker("Split Mode", selection: $splitMode) {
                        ForEach([SplitMode.even, .incomeProportional, .personal, .treat, .paidForPartner]) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                }
            }
            .navigationTitle("Add Recurring")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !name.isEmpty, let amt = Decimal(string: amountText), amt > 0 else { return }
                        let item = RecurringItem(
                            name: name,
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
                    }
                    .fontWeight(.semibold)
                    .disabled(name.isEmpty || (Decimal(string: amountText) ?? 0) <= 0)
                }
            }
            .onAppear {
                if let first = model.data.accounts.first { accountId = first.id }
            }
        }
    }
}
