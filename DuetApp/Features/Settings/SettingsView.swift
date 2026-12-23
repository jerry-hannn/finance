import SwiftUI
import DuetCore

/// Couple profile settings, Fair Split take-home income configurator, CSV tools, and fresh-start controls.
struct SettingsView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var householdName = ""
    @State private var partnerAName = ""
    @State private var partnerAEmoji = ""
    @State private var partnerAIncome = ""
    @State private var partnerBName = ""
    @State private var partnerBEmoji = ""
    @State private var partnerBIncome = ""
    @State private var activeRole: PartnerRole = .partnerA
    @State private var defaultSplitMode: SplitMode = .even
    @State private var showCSVSheet = false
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
                Section("Couple Identity") {
                    TextField("Household Name", text: $householdName)
                    Picker("Who is using this phone?", selection: $activeRole) {
                        Text("\(partnerAEmoji) \(partnerAName)").tag(PartnerRole.partnerA)
                        Text("\(partnerBEmoji) \(partnerBName)").tag(PartnerRole.partnerB)
                    }
                    Picker("Default Split Mode", selection: $defaultSplitMode) {
                        ForEach([SplitMode.even, .incomeProportional, .personal, .treat]) { mode in
                            Text("\(mode.emoji) \(mode.displayName)").tag(mode)
                        }
                    }
                }

                Section("Partner 1 & Take-Home Income") {
                    TextField("Name", text: $partnerAName)
                    TextField("Emoji Avatar", text: $partnerAEmoji)
                    HStack {
                        Text("Monthly Net $")
                        TextField("5800", text: $partnerAIncome)
                            .keyboardType(.decimalPad)
                    }
                }

                Section("Partner 2 & Take-Home Income") {
                    TextField("Name", text: $partnerBName)
                    TextField("Emoji Avatar", text: $partnerBEmoji)
                    HStack {
                        Text("Monthly Net $")
                        TextField("4200", text: $partnerBIncome)
                            .keyboardType(.decimalPad)
                    }
                }

                Section("Live Fair Split Preview 💫") {
                    HStack {
                        Text("\(partnerAEmoji) \(partnerAName): \(previewRatioA)%")
                            .fontWeight(.bold)
                            .foregroundStyle(DuetTheme.mint)
                        Spacer()
                        Text("\(partnerBEmoji) \(partnerBName): \(100 - previewRatioA)%")
                            .fontWeight(.bold)
                            .foregroundStyle(DuetTheme.lilac)
                    }
                }

                Section("Categories & Data") {
                    NavigationLink {
                        ManageCategoriesView()
                            .environment(model)
                    } label: {
                        Label("Custom Emoji Categories", systemImage: "tag.fill")
                    }

                    Button {
                        showCSVSheet = true
                    } label: {
                        Label("Import / Export CSV", systemImage: "tablecells.badge.ellipsis")
                    }

                    Button {
                        showFreshStartAlert = true
                    } label: {
                        Label("Start Fresh Blank Household", systemImage: "sparkles")
                            .foregroundStyle(DuetTheme.cyan)
                    }

                    Button {
                        showResetAlert = true
                    } label: {
                        Label("Reload Demo Couple Data", systemImage: "arrow.counterclockwise")
                            .foregroundStyle(DuetTheme.amber)
                    }
                }
            }
            .navigationTitle("Couple Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveProfile()
                        DuetHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .onAppear { loadFromModel() }
            .sheet(isPresented: $showCSVSheet) {
                CSVImportExportView()
                    .environment(model)
            }
            .alert("Reload Demo Couple?", isPresented: $showResetAlert) {
                Button("Reload Demo", role: .destructive) {
                    model.resetToDemoData()
                    loadFromModel()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Replaces current data with the Alex & Maya demo couple dataset.")
            }
            .alert("Start Fresh Blank Household?", isPresented: $showFreshStartAlert) {
                Button("Start Fresh", role: .destructive) {
                    saveProfile()
                    model.startFreshHousehold(profile: model.profile)
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Clears demo transactions so you and your partner can input your own accounts and expenses from scratch.")
            }
        }
    }

    private func loadFromModel() {
        let p = model.profile
        householdName = p.householdName
        partnerAName = p.partnerA.name
        partnerAEmoji = p.partnerA.emoji
        partnerAIncome = "\(p.partnerA.monthlyNetIncome)"
        partnerBName = p.partnerB.name
        partnerBEmoji = p.partnerB.emoji
        partnerBIncome = "\(p.partnerB.monthlyNetIncome)"
        activeRole = p.activeUserRole
        defaultSplitMode = p.defaultSplitMode
    }

    private func saveProfile() {
        var updated = model.profile
        updated.householdName = householdName.isEmpty ? "\(partnerAName) & \(partnerBName)" : householdName
        updated.partnerA.name = partnerAName.isEmpty ? "Partner A" : partnerAName
        updated.partnerA.emoji = partnerAEmoji.isEmpty ? "🧢" : partnerAEmoji
        updated.partnerA.monthlyNetIncome = Decimal(string: partnerAIncome) ?? updated.partnerA.monthlyNetIncome
        updated.partnerB.name = partnerBName.isEmpty ? "Partner B" : partnerBName
        updated.partnerB.emoji = partnerBEmoji.isEmpty ? "✨" : partnerBEmoji
        updated.partnerB.monthlyNetIncome = Decimal(string: partnerBIncome) ?? updated.partnerB.monthlyNetIncome
        updated.activeUserRole = activeRole
        updated.defaultSplitMode = defaultSplitMode
        model.updateProfile(updated)
    }
}
