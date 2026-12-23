import SwiftUI
import DuetCore
#if canImport(CloudKit)
import CloudKit
#endif

/// Two-phone iCloud Sync & Partner Pairing screen.
struct CloudSyncView: View {
    @Environment(DuetAppModel.self) private var model
    @Environment(CloudSyncManager.self) private var cloudSync
    @Environment(\.dismiss) private var dismiss

    @State private var isPreparingInvite = false
    @State private var inviteError: String?
    #if canImport(CloudKit)
    @State private var sharePayload: (share: CKShare, container: CKContainer)?
    @State private var showShareSheet = false
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statusCard

                    actionsCard

                    setupChecklistCard
                }
                .padding(16)
            }
            .background(DuetTheme.canvas.ignoresSafeArea())
            .navigationTitle("Two-Phone Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            #if canImport(CloudKit) && canImport(UIKit)
            .sheet(isPresented: $showShareSheet) {
                if let payload = sharePayload {
                    CloudSharingSheet(share: payload.share, container: payload.container)
                }
            }
            #endif
        }
    }

    private var statusCard: some View {
        let icloudReady = CloudSyncManager.isICloudAvailableOnDevice
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                SymbolBadge(
                    systemName: icloudReady ? "icloud.fill" : "icloud.slash",
                    tint: icloudReady ? DuetTheme.mint : DuetTheme.amber,
                    size: 40
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(icloudReady ? "iCloud Available" : "Local Storage Only")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DuetTheme.textPrimary)
                    Text(cloudSync.status.label)
                        .font(.caption)
                        .foregroundStyle(DuetTheme.textSecondary)
                }

                Spacer()
            }

            Divider().overlay(DuetTheme.separator)

            Toggle("Enable iCloud Two-Phone Sync", isOn: Binding(
                get: { cloudSync.isSyncEnabled },
                set: { enabled in
                    cloudSync.isSyncEnabled = enabled
                    if enabled {
                        Task { await cloudSync.syncNow(model: model) }
                    }
                }
            ))
            .font(.subheadline)
            .tint(DuetTheme.mint)

            Text("Uses Apple CloudKit with record-level conflict merging so both iPhones can log expenses and swipe 50/50 or Solo offline without overwriting each other.")
                .font(.caption)
                .foregroundStyle(DuetTheme.textSecondary)
        }
        .duetCard()
    }

    private var actionsCard: some View {
        VStack(spacing: 10) {
            Button {
                Task {
                    await cloudSync.syncNow(model: model)
                    DuetHaptics.tap()
                }
            } label: {
                Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DuetTheme.canvas)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white))
            }
            .disabled(!cloudSync.isSyncEnabled)

            #if canImport(CloudKit)
            Button {
                prepareInvite()
            } label: {
                HStack(spacing: 6) {
                    if isPreparingInvite {
                        ProgressView().tint(DuetTheme.textPrimary)
                    } else {
                        Image(systemName: "person.badge.plus")
                    }
                    Text("Invite Partner via iCloud")
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(DuetTheme.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(DuetTheme.surfaceElevated)
                )
            }
            .disabled(isPreparingInvite)
            #endif

            if let err = inviteError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(DuetTheme.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .duetCard()
    }

    private var setupChecklistCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Xcode Setup for Physical iPhones")

            checklistRow(step: "1", text: "In Xcode, select the Duet target -> Signing & Capabilities and pick your Apple Developer Team.")
            Divider().overlay(DuetTheme.separator)
            checklistRow(step: "2", text: "Click + Capability -> add iCloud, check CloudKit, and create/select a container (e.g. iCloud.com.duetmoney.duet).")
            Divider().overlay(DuetTheme.separator)
            checklistRow(step: "3", text: "Optional: add App Groups (group.com.duetmoney.duet) so Shortcuts & future Widgets share the exact same store.")
        }
        .duetCard()
    }

    private func checklistRow(step: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(step)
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

    #if canImport(CloudKit)
    private func prepareInvite() {
        isPreparingInvite = true
        inviteError = nil
        Task {
            defer { isPreparingInvite = false }
            do {
                let result = try await cloudSync.preparePartnerShare(model: model)
                sharePayload = result
                showShareSheet = true
            } catch {
                inviteError = error.localizedDescription
            }
        }
    }
    #endif
}
