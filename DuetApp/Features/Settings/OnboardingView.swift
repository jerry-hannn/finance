import SwiftUI
import DuetCore
#if canImport(UIKit)
import UIKit
#endif

/// Modern guided setup flow supporting both Phone 1 (Create Household + Pair Cloudflare + Connect Plaid)
/// and Phone 2 (Join Partner's Household via Invite Code + Choose Active Partner).
struct OnboardingView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(BackendSyncManager.self) private var backendSync
    @Environment(SecurityLockManager.self) private var lockManager
    @Environment(\.dismiss) private var dismiss

    /// Set true when re-launched from Settings ("Run Setup Wizard") so the user can dismiss cleanly.
    var isRelaunchFromSettings: Bool = false
    /// Optional callback invoked when the user finishes setup and taps "Connect First Bank".
    var onRequestOpenBankSync: (() -> Void)? = nil

    private enum SetupStep: Hashable {
        case welcome
        case partners
        case splitStyle
        case monthlyBudget
        case pairSync
        case joinEnterCode
        case joinChooseRole
        case ready
    }

    @State private var step: SetupStep = .welcome
    @State private var isJoinFlow = false

    // Create flow inputs
    @State private var partnerAName = ""
    @State private var partnerBName = ""
    @State private var partnerAVenmo = ""
    @State private var partnerBVenmo = ""
    @State private var showVenmoFields = false
    @State private var chosenSplitMode: SplitMode = .even
    @State private var partnerAIncome = ""
    @State private var partnerBIncome = ""
    @State private var draftBudgetAmounts: [UUID: String] = [:]
    @State private var hasCommittedFreshHousehold = false

    // Cloudflare Sync / Join inputs
    @State private var workerURLInput = ""
    @State private var signupSecret = ""
    @State private var joinCodeInput = ""
    @State private var selectedPhoneRole: PartnerRole = .partnerB
    @State private var isWorking = false
    @State private var syncError: String?
    @State private var copiedCode = false

    private var cleanNameA: String {
        let trimmed = partnerAName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Partner 1" : trimmed
    }

    private var cleanNameB: String {
        let trimmed = partnerBName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Partner 2" : trimmed
    }

    private var previewRatioA: Int {
        let incA = Double(partnerAIncome) ?? 0
        let incB = Double(partnerBIncome) ?? 0
        let total = incA + incB
        guard total > 0 else { return 50 }
        return Int(((incA / total) * 100).rounded())
    }

    private var draftBudgetTotal: Decimal {
        MonthlyBudgetDraftEditor.totalAmount(from: draftBudgetAmounts, categories: DefaultCategories.all)
    }

    private var progressFraction: Double {
        if isJoinFlow {
            switch step {
            case .joinEnterCode: return 0.5
            case .joinChooseRole: return 1.0
            default: return 0
            }
        } else {
            switch step {
            case .partners: return 0.20
            case .splitStyle: return 0.40
            case .monthlyBudget: return 0.60
            case .pairSync: return 0.80
            case .ready: return 1.0
            default: return 0
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DuetTheme.canvas.ignoresSafeArea()

                VStack(spacing: 0) {
                    if step != .welcome {
                        topProgressHeader
                    } else if isRelaunchFromSettings {
                        HStack {
                            Spacer()
                            Button("Close") { dismiss() }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 14)
                    }

                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 20) {
                            switch step {
                            case .welcome:
                                welcomeStep
                            case .partners:
                                partnersStep
                            case .splitStyle:
                                splitStyleStep
                            case .monthlyBudget:
                                monthlyBudgetStep
                            case .pairSync:
                                pairSyncStep
                            case .joinEnterCode:
                                joinEnterCodeStep
                            case .joinChooseRole:
                                joinChooseRoleStep
                            case .ready:
                                readyStep
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 20)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if !backendSync.workerURLString.isEmpty {
                workerURLInput = backendSync.workerURLString
            }
        }
    }

    // MARK: - Top Progress Header

    private var topProgressHeader: some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    goBack()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                        Text("Back")
                            .font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(DuetTheme.textSecondary)
                }

                Spacer()

                if isRelaunchFromSettings {
                    Button("Close") { dismiss() }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textSecondary)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(DuetTheme.surfaceElevated)
                    Capsule()
                        .fill(Color.white)
                        .frame(width: max(12, geo.size.width * progressFraction))
                        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: progressFraction)
                }
            }
            .frame(height: 3)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    // MARK: - Step 0: Welcome

    private var welcomeStep: some View {
        VStack(spacing: 28) {
            Spacer().frame(height: 28)

            VStack(spacing: 16) {
                // Minimal overlapping architectural partner rings
                ZStack {
                    Circle()
                        .strokeBorder(DuetTheme.mint.opacity(0.75), lineWidth: 2)
                        .frame(width: 52, height: 52)
                        .offset(x: -14)
                    Circle()
                        .strokeBorder(DuetTheme.lilac.opacity(0.75), lineWidth: 2)
                        .frame(width: 52, height: 52)
                        .offset(x: 14)
                }
                .padding(.bottom, 4)

                Text("duet")
                    .font(.system(size: 46, weight: .bold))
                    .tracking(-1.4)
                    .foregroundStyle(DuetTheme.textPrimary)

                Text("Shared money, zero spreadsheets.")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(DuetTheme.textPrimary)

                Text("Track accounts, swipe expenses 50/50 or Solo, and settle up in seconds across both iPhones.")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }

            VStack(spacing: 12) {
                Button {
                    isJoinFlow = false
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        step = .partners
                    }
                    DuetHaptics.tap()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Set Up New Household")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.canvas)
                            Text("Start here on the first iPhone")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.canvas.opacity(0.68))
                        }
                        Spacer()
                        Image(systemName: "arrow.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                    }
                    .padding(18)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white))
                }
                .buttonStyle(.plain)

                Button {
                    isJoinFlow = true
                    syncError = nil
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        step = .joinEnterCode
                    }
                    DuetHaptics.tap()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Join Partner's Household")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("Have a DUET-... invite code from your partner?")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "link")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textSecondary)
                    }
                    .padding(18)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(DuetTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(DuetTheme.borderSubtle, lineWidth: 0.75)
                            )
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 12)

            Button {
                model.resetToDemoData()
                DuetHaptics.tap()
                dismiss()
            } label: {
                Text("Explore with sample demo data")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DuetTheme.textMuted)
                    .padding(.vertical, 10)
            }
        }
    }

    // MARK: - Create Step 1: Partners

    private var partnersStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Who's in your household?")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text("Enter both first names. Your phone will default to your profile.")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            // Live Avatar Preview Pill
            HStack(spacing: 12) {
                ZStack {
                    avatarCircle(letter: String(cleanNameA.prefix(1)).uppercased(), color: DuetTheme.mint)
                        .offset(x: -10)
                    avatarCircle(letter: String(cleanNameB.prefix(1)).uppercased(), color: DuetTheme.lilac)
                        .offset(x: 10)
                }
                .frame(width: 58, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(cleanNameA) & \(cleanNameB)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("This iPhone: \(cleanNameA)")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.mint)
                }
                Spacer()
            }
            .duetCard(padding: 14)

            VStack(alignment: .leading, spacing: 14) {
                labeledField(
                    label: "YOUR FIRST NAME (THIS IPHONE)",
                    placeholder: "e.g. Jerry",
                    text: $partnerAName
                )

                Divider().overlay(DuetTheme.separator)

                labeledField(
                    label: "PARTNER'S FIRST NAME",
                    placeholder: "e.g. Alyssa",
                    text: $partnerBName
                )
            }
            .duetCard()

            // Optional Venmo collapsible section
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        showVenmoFields.toggle()
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Add Venmo Usernames (Optional)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("Pre-fills one-tap Venmo payments when settling up")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: showVenmoFields ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DuetTheme.textMuted)
                    }
                }
                .buttonStyle(.plain)

                if showVenmoFields {
                    Divider().overlay(DuetTheme.separator)
                    labeledField(
                        label: "\(cleanNameA.uppercased())'S VENMO USERNAME",
                        placeholder: "@username",
                        text: $partnerAVenmo,
                        disableAutocap: true
                    )
                    labeledField(
                        label: "\(cleanNameB.uppercased())'S VENMO USERNAME",
                        placeholder: "@username",
                        text: $partnerBVenmo,
                        disableAutocap: true
                    )
                }
            }
            .duetCard()

            primaryContinueButton(
                title: "Continue",
                disabled: partnerAName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || partnerBName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    step = .splitStyle
                }
            }
        }
    }

    // MARK: - Create Step 2: Split Style

    private var splitStyleStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Default split style")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text("You can override any single purchase with a swipe — this sets your starting preference.")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            VStack(spacing: 12) {
                splitOptionCard(
                    mode: .even,
                    icon: "equal.circle",
                    title: "50 / 50 Split",
                    subtitle: "Split shared purchases evenly down the middle. Swipe left for 50/50, right for Solo.",
                    badge: "Recommended"
                )

                splitOptionCard(
                    mode: .incomeProportional,
                    icon: "percent",
                    title: "Income-Based Fair Split",
                    subtitle: "Automatically prorate shared bills based on each partner's monthly take-home pay.",
                    badge: nil
                )
            }

            if chosenSplitMode == .incomeProportional {
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel("Monthly Take-Home Pay (After Tax)")

                    HStack(spacing: 12) {
                        labeledCurrencyField(label: cleanNameA.uppercased(), placeholder: "5500", text: $partnerAIncome)
                        labeledCurrencyField(label: cleanNameB.uppercased(), placeholder: "4500", text: $partnerBIncome)
                    }

                    // Live visual ratio bar
                    VStack(spacing: 6) {
                        HStack {
                            Text("\(cleanNameA) \(previewRatioA)%")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.mint)
                            Spacer()
                            Text("\(cleanNameB) \(100 - previewRatioA)%")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DuetTheme.lilac)
                        }

                        GeometryReader { geo in
                            HStack(spacing: 2) {
                                Capsule()
                                    .fill(DuetTheme.mint)
                                    .frame(width: max(12, geo.size.width * (Double(previewRatioA) / 100.0)))
                                Capsule()
                                    .fill(DuetTheme.lilac)
                            }
                        }
                        .frame(height: 6)
                    }
                }
                .duetCard()
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            primaryContinueButton(title: "Continue", disabled: false) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    step = .monthlyBudget
                }
            }
        }
    }

    // MARK: - Create Step 3: Monthly Budget

    private var monthlyBudgetStep: some View {
        let total = draftBudgetTotal
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Set your monthly budget")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text("Enter a monthly household total to auto-split, or dial in only the categories you want to track.")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            MonthlyBudgetDraftEditor(
                categories: DefaultCategories.all,
                draftAmounts: $draftBudgetAmounts,
                currencyCode: model.profile.currencyCode
            )

            VStack(spacing: 10) {
                primaryContinueButton(
                    title: total > 0
                        ? "Continue with \(CurrencyFormatter.formatWhole(total, currencyCode: model.profile.currencyCode))/mo"
                        : "Continue Without a Budget",
                    disabled: false
                ) {
                    commitCreatedHouseholdLocally(includeBudgets: total > 0)
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        step = .pairSync
                    }
                }

                if total > 0 {
                    Button {
                        draftBudgetAmounts = [:]
                        commitCreatedHouseholdLocally(includeBudgets: false)
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                            step = .pairSync
                        }
                    } label: {
                        Text("Skip — set up budgets later")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                }
            }
        }
    }

    // MARK: - Create Step 4: Cloudflare Two-Phone Sync

    private var pairSyncStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Connect sync & banks")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text("Link your free Cloudflare Worker so both iPhones stay synced and Plaid can pull your accounts.")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            if backendSync.isConfigured, let code = backendSync.inviteCode {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        SymbolBadge(systemName: "checkmark.circle.fill", tint: DuetTheme.mint, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Household Sync Active")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DuetTheme.textPrimary)
                            Text("Share this invite code with \(cleanNameB)")
                                .font(.caption)
                                .foregroundStyle(DuetTheme.textSecondary)
                        }
                    }

                    HStack {
                        Text(code)
                            .font(.system(.subheadline, design: .monospaced).weight(.bold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        Spacer()
                        Button {
                            #if canImport(UIKit)
                            UIPasteboard.general.string = code
                            #endif
                            copiedCode = true
                            DuetHaptics.success()
                        } label: {
                            Text(copiedCode ? "Copied" : "Copy Code")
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
                .duetCard()

                primaryContinueButton(title: "Continue", disabled: false) {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        step = .ready
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    labeledField(
                        label: "CLOUDFLARE WORKER URL",
                        placeholder: "https://duet-sync.duet-core.workers.dev",
                        text: $workerURLInput,
                        disableAutocap: true,
                        isMonospaced: true
                    )

                    Divider().overlay(DuetTheme.separator)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("SIGNUP PASSPHRASE (IF CONFIGURED)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DuetTheme.textMuted)
                        SecureField("Optional DUET_SIGNUP_SECRET", text: $signupSecret)
                            .font(.subheadline)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                    }

                    if let err = syncError {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(DuetTheme.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        createCloudHousehold()
                    } label: {
                        HStack(spacing: 8) {
                            if isWorking { ProgressView().tint(DuetTheme.canvas) }
                            Text("Connect & Generate Invite Code")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.canvas)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                    }
                    .disabled(isWorking || workerURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .duetCard()

                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        step = .ready
                    }
                } label: {
                    Text("Skip for now (use offline on this iPhone)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DuetTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }
        }
    }

    // MARK: - Join Step 1 (Phone 2): Enter Invite Code

    private var joinEnterCodeStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Join your partner")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text("Enter the Cloudflare Worker URL and the DUET-... invite code from your partner's iPhone.")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            VStack(alignment: .leading, spacing: 14) {
                labeledField(
                    label: "CLOUDFLARE WORKER URL",
                    placeholder: "https://duet-sync.duet-core.workers.dev",
                    text: $workerURLInput,
                    disableAutocap: true,
                    isMonospaced: true
                )

                Divider().overlay(DuetTheme.separator)

                VStack(alignment: .leading, spacing: 6) {
                    Text("PARTNER INVITE CODE")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DuetTheme.textMuted)
                    TextField("DUET-XXXX-XXXX-XXXX", text: $joinCodeInput)
                        .font(.subheadline.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
                }

                if let err = syncError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .duetCard()

            Button {
                joinCloudHousehold()
            } label: {
                HStack(spacing: 8) {
                    if isWorking { ProgressView().tint(DuetTheme.canvas) }
                    Text("Join Household")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DuetTheme.canvas)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
            }
            .disabled(
                isWorking
                    || workerURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || joinCodeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
        }
    }

    // MARK: - Join Step 2 (Phone 2): Choose Active Partner + Face ID

    private var joinChooseRoleStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Which partner are you?")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text("Joined \(model.profile.householdName). Pick who uses this iPhone so new expenses default to you.")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            HStack(spacing: 12) {
                partnerChoiceCard(partner: model.profile.partnerA, role: .partnerA)
                partnerChoiceCard(partner: model.profile.partnerB, role: .partnerB)
            }

            faceIDToggleCard

            primaryContinueButton(title: "Start Using Duet", disabled: false) {
                var updated = model.profile
                updated.activeUserRole = selectedPhoneRole
                updated.hasCompletedOnboarding = true
                model.updateProfile(updated)
                DuetHaptics.success()
                dismiss()
            }
        }
    }

    // MARK: - Create Step 5: Ready & Launch

    private var readyStep: some View {
        let budgetTotal = model.budgetOverview.totalEffectiveBudget
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("You're all set")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text("Your household is ready. Enable Face ID if you'd like balances hidden in the app switcher.")
                    .font(.subheadline)
                    .foregroundStyle(DuetTheme.textSecondary)
            }

            VStack(spacing: 12) {
                summaryRow(label: "Household", value: model.profile.householdName)
                Divider().overlay(DuetTheme.separator)
                summaryRow(label: "This iPhone", value: model.profile.partnerA.name)
                Divider().overlay(DuetTheme.separator)
                summaryRow(label: "Default Split", value: model.profile.defaultSplitMode.displayName)
                Divider().overlay(DuetTheme.separator)
                summaryRow(
                    label: "Monthly Budget",
                    value: budgetTotal > 0 ? "\(model.formatWhole(budgetTotal)) / mo" : "Not set yet",
                    valueColor: budgetTotal > 0 ? DuetTheme.textPrimary : DuetTheme.textSecondary
                )
                Divider().overlay(DuetTheme.separator)
                summaryRow(
                    label: "Two-Phone Sync",
                    value: backendSync.isConfigured ? "Cloudflare Active" : "Local Only",
                    valueColor: backendSync.isConfigured ? DuetTheme.mint : DuetTheme.textSecondary
                )
            }
            .duetCard()

            faceIDToggleCard

            VStack(spacing: 10) {
                if backendSync.isConfigured, let openBanks = onRequestOpenBankSync {
                    Button {
                        finishCreateFlow()
                        openBanks()
                    } label: {
                        Label("Connect First Bank (Plaid)", systemImage: "building.columns")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.canvas)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                    }

                    Button {
                        finishCreateFlow()
                    } label: {
                        Text("Go to Overview")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DuetTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                } else {
                    primaryContinueButton(title: "Start Using Duet", disabled: false) {
                        finishCreateFlow()
                    }
                }
            }
        }
    }

    // MARK: - Reusable Subviews

    private var faceIDToggleCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                SymbolBadge(systemName: lockManager.biometryIconName, tint: DuetTheme.mint, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Require \(lockManager.biometryDisplayName)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text("Locks Duet & hides balances in the app switcher")
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { lockManager.isLockEnabled },
                    set: { enabled in
                        if enabled {
                            Task { await lockManager.requestEnableLock() }
                        } else {
                            lockManager.disableLock()
                        }
                    }
                ))
                .labelsHidden()
                .tint(DuetTheme.mint)
                .disabled(lockManager.isAuthenticating)
            }

            if let statusMessage = lockManager.setupStatusMessage {
                VStack(alignment: .leading, spacing: 6) {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)

                    if lockManager.needsSystemSettingsForBiometrics {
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
                .padding(.leading, 50)
            }
        }
        .duetCard(padding: 14)
        .onDisappear {
            lockManager.clearSetupMessage()
        }
    }

    private func splitOptionCard(mode: SplitMode, icon: String, title: String, subtitle: String, badge: String?) -> some View {
        let selected = (chosenSplitMode == mode)
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                chosenSplitMode = mode
            }
            DuetHaptics.tap()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(selected ? DuetTheme.mint : DuetTheme.textSecondary)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DuetTheme.textPrimary)
                        if let badge {
                            Text(badge)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(DuetTheme.mint)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(DuetTheme.mint.opacity(0.14)))
                        }
                    }
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.white : DuetTheme.textMuted)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                    .fill(DuetTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                            .strokeBorder(selected ? Color.white.opacity(0.6) : DuetTheme.borderSubtle, lineWidth: selected ? 1.2 : 0.75)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func partnerChoiceCard(partner: Partner, role: PartnerRole) -> some View {
        let selected = (selectedPhoneRole == role)
        return Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                selectedPhoneRole = role
            }
            DuetHaptics.tap()
        } label: {
            VStack(spacing: 10) {
                PartnerAvatar(partner: partner, size: 48)
                Text(partner.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DuetTheme.textPrimary)
                Text(selected ? "This iPhone" : "Tap to select")
                    .font(.caption2)
                    .foregroundStyle(selected ? DuetTheme.mint : DuetTheme.textMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .background(
                RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                    .fill(DuetTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: DuetTheme.cardRadius, style: .continuous)
                            .strokeBorder(selected ? Color.white.opacity(0.65) : DuetTheme.borderSubtle, lineWidth: selected ? 1.25 : 0.75)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func labeledField(
        label: String,
        placeholder: String,
        text: Binding<String>,
        disableAutocap: Bool = false,
        isMonospaced: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(DuetTheme.textMuted)
            TextField(placeholder, text: text)
                .font(isMonospaced ? .caption.monospaced() : .subheadline)
                .textInputAutocapitalization(disableAutocap ? .never : .words)
                .autocorrectionDisabled(disableAutocap)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
        }
    }

    private func labeledCurrencyField(label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(DuetTheme.textMuted)
            HStack(spacing: 4) {
                Text("$")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DuetTheme.textMuted)
                TextField(placeholder, text: text)
                    .font(.subheadline.monospacedDigit())
                    .keyboardType(.decimalPad)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DuetTheme.surfaceElevated))
        }
    }

    private func summaryRow(label: String, value: String, valueColor: Color = DuetTheme.textPrimary) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(DuetTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(valueColor)
        }
    }

    private func avatarCircle(letter: String, color: Color) -> some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.2))
                .overlay(Circle().strokeBorder(DuetTheme.canvas, lineWidth: 2))
            Text(letter)
                .font(.caption.weight(.bold))
                .foregroundStyle(color)
        }
        .frame(width: 34, height: 34)
    }

    private func primaryContinueButton(title: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: {
            DuetHaptics.tap()
            action()
        }) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DuetTheme.canvas)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(disabled ? Color.white.opacity(0.35) : Color.white)
                )
        }
        .disabled(disabled)
    }

    // MARK: - Actions

    private func goBack() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
            switch step {
            case .partners, .joinEnterCode:
                step = .welcome
            case .splitStyle:
                step = .partners
            case .monthlyBudget:
                step = .splitStyle
            case .pairSync:
                step = .monthlyBudget
            case .ready:
                step = .pairSync
            case .joinChooseRole:
                step = .joinEnterCode
            case .welcome:
                break
            }
        }
    }

    private func commitCreatedHouseholdLocally(includeBudgets: Bool) {
        let nameA = cleanNameA
        let nameB = cleanNameB
        let venmoA = partnerAVenmo.trimmingCharacters(in: .whitespacesAndNewlines)
        let venmoB = partnerBVenmo.trimmingCharacters(in: .whitespacesAndNewlines)
        let incA = Decimal(string: partnerAIncome) ?? 5000
        let incB = Decimal(string: partnerBIncome) ?? 5000

        let profile = CoupleProfile(
            householdName: "\(nameA) & \(nameB)",
            partnerA: Partner(
                role: .partnerA,
                name: nameA,
                initials: String(nameA.prefix(1)).uppercased(),
                accentHex: "#34D399",
                monthlyNetIncome: incA,
                venmoHandle: venmoA.isEmpty ? nil : venmoA
            ),
            partnerB: Partner(
                role: .partnerB,
                name: nameB,
                initials: String(nameB.prefix(1)).uppercased(),
                accentHex: "#A78BFA",
                monthlyNetIncome: incB,
                venmoHandle: venmoB.isEmpty ? nil : venmoB
            ),
            defaultSplitMode: chosenSplitMode,
            activeUserRole: .partnerA,
            hasCompletedOnboarding: false
        )
        let budgets: [BudgetItem] = includeBudgets
            ? MonthlyBudgetDraftEditor.buildBudgetItems(
                from: draftBudgetAmounts,
                existingBudgets: hasCommittedFreshHousehold ? model.data.budgets : [],
                categories: DefaultCategories.all
            )
            : []

        if hasCommittedFreshHousehold {
            model.updateProfile(profile)
            model.replaceBudgets(budgets)
        } else {
            // Start clean with zero fake placeholder accounts and only the budgets the user configured
            model.startFreshHousehold(profile: profile, budgets: budgets, seedStarterAccounts: false)
            hasCommittedFreshHousehold = true
        }
    }

    private func createCloudHousehold() {
        isWorking = true
        syncError = nil
        Task {
            defer { isWorking = false }
            do {
                try await backendSync.createHousehold(
                    urlString: workerURLInput,
                    signupSecret: signupSecret.isEmpty ? nil : signupSecret,
                    model: model
                )
                DuetHaptics.success()
            } catch {
                syncError = error.localizedDescription
            }
        }
    }

    private func joinCloudHousehold() {
        isWorking = true
        syncError = nil
        Task {
            defer { isWorking = false }
            do {
                try await backendSync.joinHousehold(
                    urlString: workerURLInput,
                    inviteCode: joinCodeInput,
                    model: model
                )
                selectedPhoneRole = .partnerB
                DuetHaptics.success()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    step = .joinChooseRole
                }
            } catch {
                syncError = error.localizedDescription
            }
        }
    }

    private func finishCreateFlow() {
        var finalized = model.profile
        finalized.hasCompletedOnboarding = true
        model.updateProfile(finalized)
        DuetHaptics.success()
        dismiss()
    }
}
