import SwiftUI
import DuetCore

/// Recurring bills & subscriptions tracker with annualized subscription audit and one-tap "Log Paid".
struct RecurringSectionView: View {
    @Environment(DuetAppModel.self) private var model
    @State private var showAddRecurring = false

    var body: some View {
        let summary = model.recurringSummary

        VStack(spacing: 14) {
            // Summary Card
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("MONTHLY FIXED")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(DuetTheme.textMuted)
                    Text(model.formatWhole(summary.totalMonthlyFixed))
                        .font(.title2.weight(.black))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("\(summary.dueSoonCount) due within 7 days")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.cyan)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .duetCard(padding: 14)

                VStack(alignment: .leading, spacing: 4) {
                    Text("SUBSCRIPTIONS")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(DuetTheme.textMuted)
                    Text("\(model.formatWhole(summary.totalMonthlySubscriptions))/mo")
                        .font(.title2.weight(.black))
                        .monospacedDigit()
                        .foregroundStyle(DuetTheme.lilac)
                    Text("\(model.formatWhole(summary.totalAnnualSubscriptions))/yr total")
                        .font(.caption2)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .duetCard(glow: DuetTheme.lilac, padding: 14)
            }

            Button {
                showAddRecurring = true
            } label: {
                Label("Add Recurring Bill or Subscription", systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DuetTheme.canvas)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(DuetTheme.mint))
            }

            ForEach(model.data.recurringItems.sorted(by: { $0.nextDueDate < $1.nextDueDate })) { item in
                let payer = model.profile.partner(for: item.paidBy)
                HStack(spacing: 12) {
                    Text(item.emoji)
                        .font(.title2)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(DuetTheme.surfaceElevated))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        HStack(spacing: 6) {
                            Text("\(item.frequency.displayName) • Due \(item.nextDueDate.formatted(.dateTime.month(.abbreviated).day()))")
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                        HStack(spacing: 6) {
                            Text("\(payer.emoji) \(payer.name)")
                                .font(.caption2)
                                .foregroundStyle(DuetTheme.textMuted)
                            SplitModeBadge(mode: item.split.mode)
                        }
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 6) {
                        Text(model.formatCurrency(item.amount))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(DuetTheme.textPrimary)
                        Button("Log Paid") {
                            model.logRecurringPayment(id: item.id)
                            DuetHaptics.success()
                        }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(DuetTheme.canvas)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(DuetTheme.mint))
                    }
                }
                .duetCard(padding: 13)
                .contextMenu {
                    Button(role: .destructive) {
                        model.deleteRecurring(id: item.id)
                    } label: {
                        Label("Delete Recurring", systemImage: "trash")
                    }
                }
            }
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
    @State private var emoji = "🔁"
    @State private var amountText = ""
    @State private var frequency: RecurrenceFrequency = .monthly
    @State private var nextDueDate = Date()
    @State private var categoryId = DefaultCategories.subscriptionsId
    @State private var accountId = UUID()
    @State private var paidBy: PartnerRole = .partnerA
    @State private var splitMode: SplitMode = .even
    @State private var isSubscription = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Bill or Subscription") {
                    TextField("Name (e.g. Spotify Duo, Rent)", text: $name)
                    TextField("Emoji", text: $emoji)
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

                Section("Account & Couple Split") {
                    Picker("Category", selection: $categoryId) {
                        ForEach(model.data.categories.filter { !$0.isIncome }) { c in
                            Text("\(c.emoji) \(c.name)").tag(c.id)
                        }
                    }
                    Picker("Account", selection: $accountId) {
                        ForEach(model.data.accounts) { a in
                            Text("\(a.type.emoji) \(a.name)").tag(a.id)
                        }
                    }
                    Picker("Paid By", selection: $paidBy) {
                        Text("\(model.profile.partnerA.emoji) \(model.profile.partnerA.name)").tag(PartnerRole.partnerA)
                        Text("\(model.profile.partnerB.emoji) \(model.profile.partnerB.name)").tag(PartnerRole.partnerB)
                    }
                    Picker("Split Mode", selection: $splitMode) {
                        ForEach([SplitMode.even, .incomeProportional, .personal, .treat, .paidForPartner]) { mode in
                            Text("\(mode.emoji) \(mode.displayName)").tag(mode)
                        }
                    }
                }
            }
            .navigationTitle("Add Recurring")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !name.isEmpty, let amt = Decimal(string: amountText), amt > 0 else { return }
                        let item = RecurringItem(
                            name: name,
                            emoji: emoji.isEmpty ? "🔁" : emoji,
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
                    .fontWeight(.bold)
                    .disabled(name.isEmpty || (Decimal(string: amountText) ?? 0) <= 0)
                }
            }
            .onAppear {
                if let first = model.data.accounts.first { accountId = first.id }
            }
        }
    }
}
