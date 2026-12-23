import Foundation
import Observation
import DuetCore
#if canImport(CloudKit)
import CloudKit
#endif
#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI
import UIKit
#endif

public enum CloudSyncStatus: Equatable, Sendable {
    case localOnly
    case ready
    case syncing
    case synced(Date)
    case error(String)

    public var label: String {
        switch self {
        case .localOnly: return "Local only"
        case .ready: return "Ready to sync"
        case .syncing: return "Syncing..."
        case .synced(let date):
            return "Synced \(date.formatted(date: .omitted, time: .shortened))"
        case .error(let msg): return msg
        }
    }
}

/// Manages zero-server two-phone household sync over Apple CloudKit (`CKShare`).
/// Uses `WorkspaceMerger` so concurrent expenses and swipes from both iPhones merge cleanly.
@MainActor
@Observable
public final class CloudSyncManager {
    private static let enabledKey = "com.duetmoney.cloudSyncEnabled"
    private static let zoneName = "DuetHouseholdZone"
    private static let recordType = "DuetHouseholdSnapshot"
    private static let recordName = "household-snapshot"

    public var isSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSyncEnabled, forKey: Self.enabledKey)
            if !isSyncEnabled {
                status = .localOnly
            }
        }
    }

    public var status: CloudSyncStatus = .localOnly
    public var lastSyncedAt: Date?
    public var isPairedWithPartner: Bool = false

    #if canImport(CloudKit)
    public var activeShare: CKShare?
    #endif

    public init() {
        let enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        self.isSyncEnabled = enabled
        self.status = enabled && Self.isICloudAvailableOnDevice ? .ready : .localOnly
    }

    /// Safe runtime check: returns true only when the app is signed with iCloud capability
    /// and the user is signed into an Apple Account on the device. Prevents unsigned Simulator crashes.
    public static var isICloudAvailableOnDevice: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }

    /// Pulls any remote household snapshot (from shared or private CloudKit zone), merges with local
    /// using `WorkspaceMerger`, and pushes the merged state back so both phones stay in sync.
    public func syncNow(model: DuetAppModel) async {
        guard isSyncEnabled else {
            status = .localOnly
            return
        }
        guard Self.isICloudAvailableOnDevice else {
            status = .error("Sign into iCloud & enable CloudKit capability in Xcode")
            return
        }

        #if canImport(CloudKit)
        status = .syncing
        do {
            let container = CKContainer.default()
            let accountStatus = try await container.accountStatus()
            guard accountStatus == .available else {
                status = .error("iCloud account unavailable")
                return
            }

            // 1. Check whether this device is an invited partner using a shared zone.
            let (database, zoneID) = try await resolveTargetDatabaseAndZone(container: container)
            let recordID = CKRecord.ID(recordName: Self.recordName, zoneID: zoneID)

            // 2. Fetch remote snapshot if present, and merge cleanly via WorkspaceMerger.
            var remoteRecord: CKRecord?
            do {
                let fetched = try await database.record(for: recordID)
                remoteRecord = fetched
                if let asset = fetched["payload"] as? CKAsset,
                   let fileURL = asset.fileURL,
                   let rawData = try? Data(contentsOf: fileURL) {
                    let decoder = JSONDecoder()
                    decoder.dateDecodingStrategy = .iso8601
                    if let remoteWorkspace = try? decoder.decode(DuetWorkspaceData.self, from: rawData) {
                        model.mergeRemoteWorkspace(remoteWorkspace)
                    }
                }
            } catch let ckError as CKError where ckError.code == .unknownItem {
                remoteRecord = nil
            }

            // 3. Push the merged snapshot back as a CKAsset so multi-year ledgers stay well below record limits.
            let recordToSave = remoteRecord ?? CKRecord(recordType: Self.recordType, recordID: recordID)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let encoded = try encoder.encode(model.data)
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("duet_sync_\(UUID().uuidString).json")
            try encoded.write(to: tempURL, options: .atomic)
            defer { try? FileManager.default.removeItem(at: tempURL) }

            recordToSave["payload"] = CKAsset(fileURL: tempURL)
            recordToSave["lastModifiedAt"] = model.data.lastModifiedAt as NSDate
            recordToSave["householdName"] = model.profile.householdName as NSString

            _ = try await database.save(recordToSave)

            let now = Date()
            lastSyncedAt = now
            status = .synced(now)
        } catch {
            status = .error(error.localizedDescription)
        }
        #else
        status = .localOnly
        #endif
    }

    #if canImport(CloudKit)
    /// Prepares or fetches the household `CKShare` so the owner can invite their partner via iMessage / AirDrop.
    public func preparePartnerShare(model: DuetAppModel) async throws -> (CKShare, CKContainer) {
        guard Self.isICloudAvailableOnDevice else {
            throw NSError(
                domain: "DuetCloudSync",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Enable iCloud + CloudKit in Xcode Signing & Capabilities and sign into iCloud on this iPhone."]
            )
        }

        let container = CKContainer.default()
        let privateDB = container.privateCloudDatabase
        let zone = CKRecordZone(zoneName: Self.zoneName)
        _ = try await privateDB.save(zone)

        let recordID = CKRecord.ID(recordName: Self.recordName, zoneID: zone.zoneID)
        let rootRecord: CKRecord
        do {
            rootRecord = try await privateDB.record(for: recordID)
        } catch let ckError as CKError where ckError.code == .unknownItem {
            rootRecord = CKRecord(recordType: Self.recordType, recordID: recordID)
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(model.data)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("duet_share_\(UUID().uuidString).json")
        try encoded.write(to: tempURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        rootRecord["payload"] = CKAsset(fileURL: tempURL)
        rootRecord["lastModifiedAt"] = model.data.lastModifiedAt as NSDate
        rootRecord["householdName"] = model.profile.householdName as NSString

        if let shareRef = rootRecord.share,
           let existingShare = (try? await privateDB.record(for: shareRef.recordID)) as? CKShare {
            activeShare = existingShare
            isPairedWithPartner = true
            return (existingShare, container)
        }

        let share = CKShare(rootRecord: rootRecord)
        share[CKShare.SystemFieldKey.title] = "\(model.profile.householdName) on Duet" as NSString
        share.publicPermission = .none

        let (saveResults, _) = try await privateDB.modifyRecords(
            saving: [rootRecord, share],
            deleting: [],
            savePolicy: .changedKeys
        )
        for (_, result) in saveResults {
            if case .failure(let recordError) = result {
                throw recordError
            }
        }
        activeShare = share
        isPairedWithPartner = true
        return (share, container)
    }

    /// Accepts an incoming `CKShare.Metadata` invite on the partner's phone.
    public func acceptShare(metadata: CKShare.Metadata, model: DuetAppModel) async {
        guard Self.isICloudAvailableOnDevice else { return }
        status = .syncing
        do {
            let container = CKContainer.default()
            _ = try await container.accept(metadata)
            isSyncEnabled = true
            isPairedWithPartner = true
            await syncNow(model: model)
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    private func resolveTargetDatabaseAndZone(container: CKContainer) async throws -> (CKDatabase, CKRecordZone.ID) {
        let sharedDB = container.sharedCloudDatabase
        let sharedZones = try await sharedDB.allRecordZones()
        if let partnerZone = sharedZones.first(where: { $0.zoneID.zoneName == Self.zoneName }) {
            isPairedWithPartner = true
            return (sharedDB, partnerZone.zoneID)
        }

        let privateDB = container.privateCloudDatabase
        let zone = CKRecordZone(zoneName: Self.zoneName)
        _ = try await privateDB.save(zone)
        return (privateDB, zone.zoneID)
    }
    #endif
}

#if canImport(SwiftUI) && canImport(UIKit) && canImport(CloudKit)
/// Native Apple iCloud Sharing sheet so one partner can invite the other via iMessage or link.
struct CloudSharingSheet: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        return controller
    }

    func updateUIViewController(_ uiViewController: UICloudSharingController, context: Context) {}
}
#endif
