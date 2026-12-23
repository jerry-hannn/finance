import SwiftUI
import DuetCore

/// Couple profile settings, Fair Split income configurator, Venmo handles, Face ID lock,
/// Apple Pay Auto-Capture, Two-Phone CloudKit Sync, and CSV tools.
struct SettingsView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(SecurityLockManager.self) private var lockManager
    @Environment(CloudSyncManager.self) private var cloudSync
    @Environment(BackendSyncManager.self) private var backendSync
    @Environment(\.dismiss) private var dismiss

    @State private var householdName = ""
    @State private var partnerAName = ""
    @State private var partnerAInitials = ""
    @State private var partnerAIncome = ""
    @State private var partnerAVenmo = ""
    @State private var partnerBName = ""
    @State private var partnerBInitials = ""
    @State private var partnerBIncome = ""
    @State private var partnerBVenmo = ""
    @State private var activeRole: PartnerRole = .partnerA
    @State private var defaultSplitMode: SplitMode = .even
    @State private var showCSVSheet = false
    @State private var showApplePaySetup = false
    @State private var showCloudSync = false
    @State private var showResetAlert = false
    @State private var showFreshStartAlert = false

    private var previewRatioA: Int {
        let incA = Double(partnerAIncome) ?? 0
        let incB = Double(partnerBIncome) ?? 0
        let total = incA + incB
        guard total > 0 else { return 50 }
        return Int(((incA / total) * 100).rounded())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Sync, Capture & Privacy") {
                    Button {
                        showCloudSync = true
                    } label: {
                        HStack {
                            Label("Two-Phone Sync (Cloudflare)", systemImage: "bolt.horizontal.icloud")
                            Spacer()
                            Text(backendSync.status.label)
                                .font(.caption)
                                .foregroundStyle(backendSync.isConfigured ? DuetTheme.mint : DuetTheme.textSecondary)
                        }
                    }

                    Button {
                        showApplePaySetup = true
                    } label: {
                        Label("Apple Pay Shortcuts (Optional)", systemImage: "wave.3.right")
                    }

                    Toggle(isOn: Binding(
                        get: { lockManager.isLockEnabled },
                        set: { lockManager.isLockEnabled = $0 }
                    )) {
                        Label("Require \(lockManager.biometryDisplayName)", systemImage: lockManager.biometryIconName)
                    }
                    .tint(DuetTheme.mint)
                }

                Section("Household") {
                    TextField("Household Name", text: $householdName)
                    Picker("Active Partner on This Phone", selection: $activeRole) {
                        Text(partnerAName).tag(PartnerRole.partnerA)
                        Text(partnerBName).tag(PartnerRole.partnerB)
                    }
                    Picker("Default Split Mode", selection: $defaultSplitMode) {
                        ForEach([SplitMode.even, .incomeProportional, .personal, .treat]) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                }

                Section("Partner 1") {
                    TextField("Name", text: $partnerAName)
                    TextField("Initials (1-2 letters)", text: $partnerAInitials)
                    HStack {
                        Text("Monthly Net $")
                        TextField("5800", text: $partnerAIncome)
                            .keyboardType(.decimalPad)
                    }
                    TextField("Venmo handle (e.g. @alex-k)", text: $partnerAVenmo)
                        .autocorrectionDisabled()
                }

                Section("Partner 2") {
                    TextField("Name", text: $partnerBName)
                    TextField("Initials (1-2 letters)", text: $partnerBInitials)
                    HStack {
                        Text("Monthly Net $")
                        TextField("4200", text: $partnerBIncome)
                            .keyboardType(.decimalPad)
                    }
                    TextField("Venmo handle (e.g. @maya-lin)", text: $partnerBVenmo)
                        .autocorrectionDisabled()
                }

                Section("Fair Split Ratio") {
                    HStack {
                        Text("\(partnerAName): \(previewRatioA)%")
                            .fontWeight(.semibold)
                            .foregroundStyle(DuetTheme.mint)
                        Spacer()
                        Text("\(partnerBName): \(100 - previewRatioA)%")
                            .fontWeight(.semibold)
                            .foregroundStyle(DuetTheme.lilac)
                    }
                }

                Section("Categories & Data") {
                    NavigationLink {
                        ManageCategoriesView()
                            .environment(model)
                    } label: {
                        Label("Manage Categories", systemImage: "tag")
                    }

                    Button {
                        showCSVSheet = true
                    } label: {
                        Label("Import & Export CSV", systemImage: "tablecells")
                    }

                    Button {
                        showFreshStartAlert = true
                    } label: {
                        Label("Start Fresh Blank Household", systemImage: "plus.square.on.square")
                            .foregroundStyle(DuetTheme.textPrimary)
                    }

                    Button {
                        showResetAlert = true
                    } label: {
                        Label("Reload Demo Data", systemImage: "arrow.counterclockwise")
                            .foregroundStyle(DuetTheme.amber)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveProfile()
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear { loadFromModel() }
            .sheet(isPresented: $showCSVSheet) {
                CSVImportExportView()
                    .environment(model)
            }
            .sheet(isPresented: $showApplePaySetup) {
                ApplePaySetupView()
                    .environment(model)
            }
            .sheet(isPresented: $showCloudSync) {
                CloudSyncView()
                    .environment(model)
                    .environment(backendSync)
            }
            .alert("Reload Demo Data?", isPresented: $showResetAlert) {
                Button("Reload Demo", role: .destructive) {
                    model.resetToDemoData()
                    loadFromModel()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Replaces current data with the sample household dataset.")
            }
            .alert("Start Fresh Blank Household?", isPresented: $showFreshStartAlert) {
                Button("Start Fresh", role: .destructive) {
                    saveProfile()
                    model.startFreshHousehold(profile: model.profile)
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Clears sample transactions and creates two clean Fidelity CMA checking accounts so you can add your real cards and expenses.")
            }
        }
    }

    private func loadFromModel() {
        let p = model.profile
        householdName = p.householdName
        partnerAName = p.partnerA.name
        partnerAInitials = p.partnerA.initials
        partnerAIncome = "\(p.partnerA.monthlyNetIncome)"
        partnerAVenmo = p.partnerA.venmoHandle ?? ""
        partnerBName = p.partnerB.name
        partnerBInitials = p.partnerB.initials
        partnerBIncome = "\(p.partnerB.monthlyNetIncome)"
        partnerBVenmo = p.partnerB.venmoHandle ?? ""
        activeRole = p.activeUserRole
        defaultSplitMode = p.defaultSplitMode
    }

    private func saveProfile() {
        var updated = model.profile
        let nameA = partnerAName.isEmpty ? "Partner A" : partnerAName
        let nameB = partnerBName.isEmpty ? "Partner B" : partnerBName
        updated.householdName = householdName.isEmpty ? "\(nameA) & \(nameB)" : householdName

        updated.partnerA.name = nameA
        let initA = partnerAInitials.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        updated.partnerA.initials = initA.isEmpty ? String(nameA.prefix(1)).uppercased() : String(initA.prefix(2))
        updated.partnerA.monthlyNetIncome = Decimal(string: partnerAIncome) ?? updated.partnerA.monthlyNetIncome
        let venmoA = partnerAVenmo.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.partnerA.venmoHandle = venmoA.isEmpty ? nil : venmoA

        updated.partnerB.name = nameB
        let initB = partnerBInitials.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        updated.partnerB.initials = initB.isEmpty ? String(nameB.prefix(1)).uppercased() : String(initB.prefix(2))
        updated.partnerB.monthlyNetIncome = Decimal(string: partnerBIncome) ?? updated.partnerB.monthlyNetIncome
        let venmoB = partnerBVenmo.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.partnerB.venmoHandle = venmoB.isEmpty ? nil : venmoB

        updated.activeUserRole = activeRole
        updated.defaultSplitMode = defaultSplitMode
        model.updateProfile(updated)
    }
}
