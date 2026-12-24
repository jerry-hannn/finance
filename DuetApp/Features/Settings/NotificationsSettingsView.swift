import SwiftUI
import DuetCore
#if canImport(UIKit)
import UIKit
#endif

/// Clean matte-obsidian notification preferences for Month-End Settle Up, Partner Updates,
/// Upcoming Bills, and Bank Reconnect alerts.
struct NotificationsSettingsView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(NotificationManager.self) private var notificationManager

    @State private var testFeedbackMessage: String?

    private var partnerName: String {
        let otherRole = model.profile.otherRole(from: model.profile.activeUserRole)
        return model.profile.partner(for: otherRole).name
    }

    private var settleUpTimeBinding: Binding<Date> {
        Binding(
            get: {
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                comps.hour = notificationManager.preferences.settleUpHour
                comps.minute = notificationManager.preferences.settleUpMinute
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { newDate in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                notificationManager.preferences.settleUpHour = comps.hour ?? 19
                notificationManager.preferences.settleUpMinute = comps.minute ?? 0
                rescheduleNow()
            }
        )
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                masterPermissionCard

                if notificationManager.preferences.isEnabled {
                    settleUpCard
                    activityAlertsCard
                    testAlertCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(DuetTheme.canvas.ignoresSafeArea())
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear {
            Task { await notificationManager.refreshAuthorizationStatus() }
        }
        .onDisappear {
            notificationManager.clearSetupMessage()
        }
    }

    // MARK: - Master Permission Toggle

    private var masterPermissionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SymbolBadge(
                    systemName: notificationManager.preferences.isEnabled ? "bell.badge.fill" : "bell.slash",
                    tint: notificationManager.preferences.isEnabled ? DuetTheme.mint : DuetTheme.textSecondary,
                    size: 36
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow Notifications")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text(
                        notificationManager.preferences.isEnabled
                            ? "\(notificationManager.preferences.activeAlertCount) alert\(notificationManager.preferences.activeAlertCount == 1 ? "" : "s") active"
                            : "Reminders and updates"
                    )
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { notificationManager.preferences.isEnabled },
                    set: { enabled in
                        if enabled {
                            Task {
                                _ = await notificationManager.requestEnableNotifications(workspace: model.data)
                            }
                        } else {
                            notificationManager.disableNotifications()
                            DuetHaptics.tap()
                        }
                    }
                ))
                .labelsHidden()
                .tint(DuetTheme.mint)
                .disabled(notificationManager.isRequestingPermission)
            }

            if let statusMessage = notificationManager.setupStatusMessage {
                VStack(alignment: .leading, spacing: 6) {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)

                    if notificationManager.needsSystemSettingsForNotifications {
                        #if canImport(UIKit)
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Text("Open iOS Settings")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.mint)
                        }
                        #endif
                    }
                }
                .padding(.leading, 48)
            }
        }
        .duetCard()
    }

    // MARK: - 1. Month-End Settle Up

    private var settleUpCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Settle Up")

            HStack(spacing: 12) {
                SymbolBadge(systemName: "arrow.left.arrow.right", tint: DuetTheme.mint, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Monthly Settle Up")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Balance reminder with \(partnerName)")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { notificationManager.preferences.settleUpReminderEnabled },
                    set: { enabled in
                        notificationManager.preferences.settleUpReminderEnabled = enabled
                        rescheduleNow()
                        DuetHaptics.tap()
                    }
                ))
                .labelsHidden()
                .tint(DuetTheme.mint)
            }

            if notificationManager.preferences.settleUpReminderEnabled {
                Divider().overlay(DuetTheme.separator)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Day of Month")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DuetTheme.textSecondary)

                    Picker("Day of Month", selection: Binding(
                        get: { notificationManager.preferences.settleUpScheduleDay },
                        set: { day in
                            notificationManager.preferences.settleUpScheduleDay = day
                            rescheduleNow()
                            DuetHaptics.tap()
                        }
                    )) {
                        ForEach(SettleUpScheduleDay.allCases) { day in
                            Text(day.shortLabel).tag(day)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                HStack {
                    Text("Time")
                        .font(.subheadline)
                        .foregroundStyle(DuetTheme.textPrimary)
                    Spacer()
                    DatePicker(
                        "Time",
                        selection: settleUpTimeBinding,
                        displayedComponents: .hourAndMinute
                    )
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .tint(DuetTheme.mint)
                }

                Divider().overlay(DuetTheme.separator)

                HStack {
                    Text("Skip when balance is $0")
                        .font(.subheadline)
                        .foregroundStyle(DuetTheme.textPrimary)
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { notificationManager.preferences.onlyNotifySettleUpWhenBalanceDue },
                        set: { value in
                            notificationManager.preferences.onlyNotifySettleUpWhenBalanceDue = value
                            rescheduleNow()
                            DuetHaptics.tap()
                        }
                    ))
                    .labelsHidden()
                    .tint(DuetTheme.mint)
                }
            }
        }
        .duetCard()
    }

    // MARK: - 4, 5, 6: Partner Updates, Upcoming Bills, Bank Reconnect

    private var activityAlertsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Alerts")

            // Partner Updates
            HStack(spacing: 12) {
                SymbolBadge(systemName: "person.2.fill", tint: DuetTheme.lilac, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Partner Updates")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Settlements, splits, and charges from \(partnerName)")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { notificationManager.preferences.partnerUpdatesEnabled },
                    set: { enabled in
                        notificationManager.preferences.partnerUpdatesEnabled = enabled
                        DuetHaptics.tap()
                    }
                ))
                .labelsHidden()
                .tint(DuetTheme.mint)
            }

            Divider().overlay(DuetTheme.separator)

            // Upcoming Bills & Subscriptions
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    SymbolBadge(systemName: "calendar.badge.clock", tint: DuetTheme.amber, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Upcoming Bills")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Text("Recurring bills and subscriptions")
                            .font(.caption)
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { notificationManager.preferences.upcomingBillsEnabled },
                        set: { enabled in
                            notificationManager.preferences.upcomingBillsEnabled = enabled
                            rescheduleNow()
                            DuetHaptics.tap()
                        }
                    ))
                    .labelsHidden()
                    .tint(DuetTheme.mint)
                }

                if notificationManager.preferences.upcomingBillsEnabled {
                    HStack(spacing: 10) {
                        Text("Remind")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)

                        Picker("Lead Days", selection: Binding(
                            get: { notificationManager.preferences.upcomingBillsLeadDays },
                            set: { days in
                                notificationManager.preferences.upcomingBillsLeadDays = days
                                rescheduleNow()
                                DuetHaptics.tap()
                            }
                        )) {
                            Text("1 day").tag(1)
                            Text("2 days").tag(2)
                            Text("3 days").tag(3)
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.leading, 48)
                }
            }

            Divider().overlay(DuetTheme.separator)

            // Bank Needs Reconnect
            HStack(spacing: 12) {
                SymbolBadge(systemName: "building.columns", tint: DuetTheme.cyan, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bank Reconnect")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("When a linked bank needs sign-in")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { notificationManager.preferences.bankReconnectEnabled },
                    set: { enabled in
                        notificationManager.preferences.bankReconnectEnabled = enabled
                        DuetHaptics.tap()
                    }
                ))
                .labelsHidden()
                .tint(DuetTheme.mint)
            }
        }
        .duetCard()
    }

    // MARK: - Test Preview

    private var testAlertCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task {
                    let sent = await notificationManager.sendTestNotification(workspace: model.data)
                    if sent {
                        testFeedbackMessage = "Test alert arriving in 3 seconds"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
                            testFeedbackMessage = nil
                        }
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "paperplane.fill")
                        .font(.subheadline)
                        .foregroundStyle(DuetTheme.textPrimary)
                        .frame(width: 24)
                    Text("Send Test Notification")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Spacer()
                    if let feedback = testFeedbackMessage {
                        Text(feedback)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DuetTheme.mint)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .duetCard()
    }

    private func rescheduleNow() {
        Task {
            await notificationManager.rescheduleAll(workspace: model.data)
        }
    }
}
