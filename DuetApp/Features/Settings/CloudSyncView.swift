import SwiftUI
import DuetCore
#if canImport(UIKit)
import UIKit
#endif

/// Two-Phone Sync & Household Pairing powered by Cloudflare Workers + D1 ($0/mo, no paid Apple Developer account required).
struct CloudSyncView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(BackendSyncManager.self) private var backendSync
    @Environment(\.dismiss) private var dismiss

    enum PairingTab: String, CaseIterable {
        case create = "Create Household"
        case join = "Join with Code"
    }

    @State private var workerURLInput = ""
    @State private var signupSecret = ""
    @State private var joinCodeInput = ""
    @State private var pairingTab: PairingTab = .create
    @State private var isWorking = false
    @State private var feedbackMessage: String?
    @State private var isFeedbackError = false
    @State private var showDisconnectAlert = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if backendSync.isConfigured {
                        connectedStatusCard
                        inviteCodeCard
                        syncActionsCard
                    } else {
                        serverConfigCard
                        pairingCard
                        deployGuideCard
                    }
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Two-Phone Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            .onAppear {
                workerURLInput = backendSync.workerURLString
            }
            .alert("Disconnect Sync?", isPresented: $showDisconnectAlert) {
                Button("Disconnect", role: .destructive) {
                    backendSync.disconnectHousehold()
                    feedbackMessage = nil
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your local data stays on this iPhone, and you can reconnect anytime with your invite code.")
            }
        }
    }

    // MARK: - Connected State

    private var connectedStatusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                SymbolBadge(systemName: "checkmark.icloud", tint: DuetTheme.mint, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cloudflare Sync Active")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text(backendSync.status.label)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                Spacer()
            }

            Divider().overlay(DuetTheme.separator)

            VStack(alignment: .leading, spacing: 4) {
                Text("SERVER")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DuetTheme.textMuted)
                Text(backendSync.workerURLString)
                    .font(.caption.monospaced())
                    .foregroundStyle(DuetTheme.textSecondary)
                    .lineLimit(1)
            }

            HStack {
                Text("Connected Plaid Items")
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)
                Spacer()
                Text("\(backendSync.usedTrialSlots) / \(backendSync.maxTrialSlots) free Trial slots")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(backendSync.usedTrialSlots >= backendSync.maxTrialSlots ? DuetTheme.amber : DuetTheme.mint)
            }
        }
        .duetCard()
    }

    private var inviteCodeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Pair Partner's iPhone")
            Text("Install Duet on your partner's iPhone, open Two-Phone Sync, enter the same Worker URL, and paste this invite code.")
                .font(.caption)
                .foregroundStyle(DuetTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if let code = backendSync.inviteCode {
                HStack {
                    Text(code)
                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Spacer()
                    Button {
                        #if canImport(UIKit)
                        UIPasteboard.general.string = code
                        #endif
                        DuetHaptics.success()
                        model.showToast("Copied invite code")
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color.white))
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DuetTheme.surfaceElevated))
            }
        }
        .duetCard()
    }

    private var syncActionsCard: some View {
        VStack(spacing: 10) {
            Button {
                Task {
                    await backendSync.syncAll(model: model, forcePush: true)
                    DuetHaptics.tap()
                }
            } label: {
                HStack(spacing: 8) {
                    if backendSync.status == .syncing {
                        ProgressView().tint(DuetTheme.canvas)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    Text("Sync Now")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DuetTheme.canvas)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
            }
            .disabled(backendSync.status == .syncing)

            Button(role: .destructive) {
                showDisconnectAlert = true
            } label: {
                Text("Disconnect Server")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DuetTheme.coral)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
        }
        .duetCard()
    }

    // MARK: - Setup State

    private var serverConfigCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SymbolBadge(systemName: "bolt.horizontal.icloud", tint: DuetTheme.mint, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cloudflare Workers + D1")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("$0/mo · Free Apple ID compatible · Never pauses")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
            }

            DuetLabeledField(
                label: "Cloudflare Worker URL",
                placeholder: "https://duet-sync.duet-core.workers.dev",
                text: $workerURLInput,
                keyboard: .URL,
                disableAutocap: true,
                isMonospaced: true
            )

            HStack {
                Button {
                    testHealth()
                } label: {
                    Text("Test Connection")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(DuetTheme.surfaceElevated))
                }
                .disabled(isWorking || workerURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()

                if let health = backendSync.lastHealth {
                    Text("Live · Plaid \(health.plaidEnv.capitalized)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DuetTheme.mint)
                }
            }
        }
        .duetCard()
    }

    private var pairingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Mode", selection: $pairingTab) {
                ForEach(PairingTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            if pairingTab == .create {
                Text("Start on one iPhone to create a shared household and get an invite code for your partner.")
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("SIGNUP PASSPHRASE (OPTIONAL)")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(DuetTheme.textMuted)
                    SecureField("DUET_SIGNUP_SECRET if configured", text: $signupSecret)
                        .font(.subheadline)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(DuetTheme.surfaceElevated)
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                        )
                }

                Button {
                    runCreateHousehold()
                } label: {
                    HStack(spacing: 8) {
                        if isWorking { ProgressView().tint(DuetTheme.canvas) }
                        Text("Create & Pair Household")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DuetTheme.canvas)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
                }
                .disabled(isWorking || workerURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Text("Enter the DUET-... invite code from your partner's iPhone to sync both devices.")
                    .font(.caption)
                    .foregroundStyle(DuetTheme.textSecondary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("PARTNER INVITE CODE")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(DuetTheme.textMuted)
                    TextField("DUET-XXXX-XXXX-XXXX", text: $joinCodeInput)
                        .font(.subheadline.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(DuetTheme.surfaceElevated)
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75))
                        )
                }

                Button {
                    runJoinHousehold()
                } label: {
                    HStack(spacing: 8) {
                        if isWorking { ProgressView().tint(DuetTheme.canvas) }
                        Text("Join Household")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DuetTheme.canvas)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
                }
                .disabled(
                    isWorking
                        || workerURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || joinCodeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }

            if let msg = feedbackMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(isFeedbackError ? DuetTheme.amber : DuetTheme.mint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .duetCard()
    }

    private var deployGuideCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("5-Minute Free Deploy")
            stepRow("1", "Run `cd backend/cloudflare-worker && npm install && npx wrangler login` on your Mac.")
            Divider().overlay(DuetTheme.separator)
            stepRow("2", "Create D1 (`npx wrangler d1 create duet-db`), paste database_id in wrangler.toml, and run `npm run db:migrate:remote`.")
            Divider().overlay(DuetTheme.separator)
            stepRow("3", "Set TOKEN_ENCRYPTION_KEY, PLAID_CLIENT_ID & PLAID_SECRET via `npx wrangler secret put`, run `npm run deploy`, and paste your workers.dev URL above.")
        }
        .duetCard()
    }

    private func stepRow(_ num: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(num)
                .font(.caption2.weight(.bold))
                .foregroundStyle(DuetTheme.canvas)
                .frame(width: 20, height: 20)
                .background(Circle().fill(DuetTheme.textSecondary))
            Text(text)
                .font(.caption)
                .foregroundStyle(DuetTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Actions

    private func testHealth() {
        isWorking = true
        feedbackMessage = nil
        Task {
            defer { isWorking = false }
            do {
                let health = try await backendSync.testConnection(urlString: workerURLInput)
                isFeedbackError = false
                feedbackMessage = "Connected to \(health.service) (Plaid \(health.plaidEnv), \(health.maxTrialSlots) Trial slots)."
                DuetHaptics.success()
            } catch {
                isFeedbackError = true
                feedbackMessage = error.localizedDescription
            }
        }
    }

    private func runCreateHousehold() {
        isWorking = true
        feedbackMessage = nil
        Task {
            defer { isWorking = false }
            do {
                try await backendSync.createHousehold(
                    urlString: workerURLInput,
                    signupSecret: signupSecret.isEmpty ? nil : signupSecret,
                    model: model
                )
                isFeedbackError = false
                DuetHaptics.success()
                model.showToast("Household synced to Cloudflare")
            } catch {
                isFeedbackError = true
                feedbackMessage = error.localizedDescription
            }
        }
    }

    private func runJoinHousehold() {
        isWorking = true
        feedbackMessage = nil
        Task {
            defer { isWorking = false }
            do {
                try await backendSync.joinHousehold(
                    urlString: workerURLInput,
                    inviteCode: joinCodeInput,
                    model: model
                )
                isFeedbackError = false
                DuetHaptics.success()
                model.showToast("Paired with partner's household")
            } catch {
                isFeedbackError = true
                feedbackMessage = error.localizedDescription
            }
        }
    }
}
