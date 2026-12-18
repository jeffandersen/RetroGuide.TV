import CloudKit
import Foundation
import RetroGuideKit

extension CloudSettingsSync {
    /// The screen owns this task. A normal refresh checks account identity
    /// and merges the whole zone. Between refreshes read only the order.
    func watchChannelOrder() async {
        guard canWatchChannelOrder, !Task.isCancelled else { return }
        if channelRefresh.begin(at: .now, opening: true) {
            retry()
        }
        while canWatchChannelOrder, !Task.isCancelled {
            do { try await Task.sleep(for: channelRefresh.remaining(at: .now)) }
            catch { return }
            guard canWatchChannelOrder, !Task.isCancelled else { return }
            guard channelRefresh.begin(at: .now) else { continue }
            guard !syncInFlight, let active = engine else { continue }
            if hasPendingApplication { applyLatest() }
            let key = SharedSettings.channelOrderKey
            guard !state.replica.pending.contains(key) else { continue }
            do {
                let database = CKContainer(identifier: CloudSettingsRecords.container).privateCloudDatabase
                let record = try await database.record(for: CloudSettingsRecords.id(key, zoneID: zoneID))
                guard !Task.isCancelled, engine === active, canWatchChannelOrder, !syncInFlight else { continue }
                let remote = try CloudSettingsRecords.decode(record, zoneID: zoneID)
                let local = state.replica.records[key]?.revision
                if let local, local >= remote.revision {
                    channelDiagnostics.checked(missed: nil)
                    channelRefresh.unchanged(at: .now)
                } else {
                    // Never import this one record out of context. Fetch the
                    // channel definitions and validate the account as usual.
                    channelDiagnostics.checked(missed: remote.revision)
                    channelRefresh.receivedChange(at: .now)
                    retry()
                }
            } catch {
                guard !Task.isCancelled, engine === active, canWatchChannelOrder else { return }
                let cloud = error as? CKError
                if cloud?.code == .unknownItem {
                    // Viewers who have never reordered have no order record.
                    channelDiagnostics.checked(missed: nil)
                    channelRefresh.unchanged(at: .now)
                } else {
                    channelDiagnostics.checkFailed(error)
                    channelRefresh.failed(at: .now, retryAfter: cloud?.retryAfterSeconds)
                }
            }
        }
    }

    /// A foreground refresh reads the zone directly so a delayed push cannot
    /// make an explicit refresh rely on the engine's cached change knowledge.
    /// Its separate cursor fetches only changes since the previous refresh.
    func refreshFromServer(_ database: CKDatabase, using active: CKSyncEngine) async throws {
        var resetExpiredToken = false
        while isEnabled, engine === active {
            try Task.checkCancellation()
            do {
                let token = try state.refreshToken.map {
                    try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
                } ?? nil
                let page = try await database.recordZoneChanges(inZoneWith: zoneID, since: token,
                    resultsLimit: CloudSettingsRecords.batchSize)
                guard isEnabled, engine === active else { return }
                try Task.checkCancellation()
                guard page.deletions.isEmpty else {
                    disable()
                    message = String(localized: "The iCloud settings changed outside this app. Sync has stopped to preserve this device’s setup.")
                    return
                }
                let records = try page.modificationResultsByID.values.map { try $0.get().record }
                let cursor = try NSKeyedArchiver.archivedData(withRootObject: page.changeToken, requiringSecureCoding: true)
                try mergeRefreshPage(records, cursor: cursor)
                if !page.moreComing { return }
            } catch let error as CKError where error.code == .changeTokenExpired && !resetExpiredToken {
                resetExpiredToken = true
                state.refreshToken = nil
                try persist()
            } catch let error as CKError where error.code == .zoneNotFound && !state.joined {
                return
            }
        }
    }

    /// A malformed record cannot advance the cursor past an unapplied page.
    func mergeRefreshPage(_ records: [CKRecord], cursor: Data) throws {
        var replica = state.replica
        var fields = state.systemFields
        for record in records {
            let setting = try CloudSettingsRecords.decode(record, zoneID: zoneID)
            try replica.merge(setting)
            fields[record.recordID.recordName] = CloudSettingsRecords.fields(record)
        }
        let priorOrder = state.replica.records[SharedSettings.channelOrderKey]?.revision
        state.replica = replica
        state.systemFields = fields
        state.refreshToken = cursor
        try persist()
        channelDiagnostics.downloaded(replica, after: priorOrder)
        settingsRevision += 1
    }
}
