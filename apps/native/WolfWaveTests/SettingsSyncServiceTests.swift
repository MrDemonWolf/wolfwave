//
//  SettingsSyncServiceTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-09-22.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import XCTest

@testable import WolfWave

/// In-memory stand-in for `NSUbiquitousKeyValueStore`. Never touches iCloud.
private final class FakeSyncStore: SettingsSyncStore {
    var storage: [String: Data] = [:]
    var writes = 0
    /// Count of `data(forKey:)` calls, so a test can prove a pull consulted the store.
    var reads = 0
    var acceptsWrites = true
    var synchronizeResult = true
    let externalChangeNotificationName = Notification.Name("FakeSyncStore.changed")

    func data(forKey key: String) -> Data? {
        reads += 1
        return storage[key]
    }
    func set(_ data: Data?, forKey key: String) {
        writes += 1
        if acceptsWrites { storage[key] = data }
    }
    func synchronize() -> Bool { synchronizeResult }
}

/// `SettingsSyncService`, the opt-in iCloud KVS mirror of the settings backup.
/// Runs against `FakeSyncStore` (in-memory `SettingsSyncStore`), a throwaway
/// `UserDefaults` suite, and a private `NotificationCenter`, so it never touches
/// real iCloud or the live defaults domain. Covers push/pull ordering
/// (last-write-wins by `exportedAt`), no-echo of its own push, retry after a failed
/// synchronize, delayed startup payloads, and `flush()` only when a change is pending.
@MainActor
final class SettingsSyncServiceTests: WolfWaveTestCase {

    private var scratch: ThrowawayDefaults!
    private var defaults: UserDefaults!
    private var center: NotificationCenter!
    private var store: FakeSyncStore!
    private var backup: SettingsBackupService!
    private var recoveryBackupURL: URL!

    override func setUp() async throws {
        try await super.setUp()
        scratch = ThrowawayDefaults("SettingsSyncServiceTests")
        defaults = scratch.defaults
        center = NotificationCenter()
        store = FakeSyncStore()
        recoveryBackupURL = FileManager.default.temporaryDirectory
            .appending(path: "wolfwave-sync-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "pre-sync.json")
        backup = SettingsBackupService(
            defaults: defaults,
            center: center,
            twitchChannelProvider: { nil },
            replaceCustomCommands: { _ in false },
            replaceSongRequestBlocklist: { _ in false },
            sideEffects: SettingsBackupService.SideEffects(
                isLaunchAtLoginEnabled: { false },
                setLaunchAtLogin: { _ in .success },
                applyAppearance: { _ in },
                applyUpdatePreferences: { _ in }
            )
        )
    }

    override func tearDown() async throws {
        scratch.destroy()
        try? FileManager.default.removeItem(at: recoveryBackupURL.deletingLastPathComponent())
        try await super.tearDown()
    }

    /// A service wired to this test's fake store, backup service, defaults, and center. Defaults to
    /// zero debounce and a 60 s start-up re-check delay (the production default
    /// is 10 s), so the delayed re-check does not fire during a test.
    private func makeService(
        debounce: Duration = .zero,
        initialSyncDelay: Duration = .seconds(60)
    ) -> SettingsSyncService {
        // `store:` is an autoclosure (the real iCloud store is created lazily),
        // so the capture of this test's store has to be spelled out.
        SettingsSyncService(
            store: self.store,
            backup: backup,
            defaults: defaults,
            center: center,
            recoveryBackupURL: recoveryBackupURL,
            debounce: debounce,
            initialSyncDelay: initialSyncDelay)
    }

    /// Encoded backup as the cloud copy would hold it: one Discord setting, stamped `exportedAt`.
    private func cloudPayload(exportedAt: Date, discordEnabled: Bool) throws -> Data {
        let payload = SettingsBackup(
            format: SettingsBackup.currentFormat,
            schemaVersion: SettingsBackup.currentSchemaVersion,
            appVersion: "1.0.0",
            appBuild: "1",
            exportedAt: exportedAt,
            settings: [AppConstants.UserDefaults.discordPresenceEnabled: .bool(discordEnabled)],
            integrations: .init(twitch: nil)
        )
        return try SettingsBackupCoder().encode(payload)
    }

    // MARK: Tests

    func testDisabledServiceNeverWrites() {
        let service = makeService()
        service.push()
        XCTAssertEqual(store.writes, 0)
    }

    func testPushWritesEncodedBackup() throws {
        defaults.set(true, forKey: AppConstants.UserDefaults.discordPresenceEnabled)
        let service = makeService()
        service.setEnabled(true)
        service.push(now: Date(timeIntervalSince1970: 100))

        let data = try XCTUnwrap(store.storage[SettingsSyncService.payloadKey])
        let decoded = try SettingsBackupCoder().decode(data)
        XCTAssertEqual(decoded.settings[AppConstants.UserDefaults.discordPresenceEnabled], .bool(true))
        XCTAssertEqual(
            defaults.double(forKey: AppConstants.UserDefaults.iCloudSettingsSyncLastAppliedAt), 100)
    }

    func testPushSkipsWhenNothingChanged() {
        let service = makeService()
        service.setEnabled(true)
        service.push(now: Date(timeIntervalSince1970: 100))
        let writes = store.writes
        service.push(now: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(store.writes, writes)
    }

    func testPushUsesTimestampAfterFutureWatermark() throws {
        defaults.set(true, forKey: AppConstants.UserDefaults.discordPresenceEnabled)
        defaults.set(
            500.0, forKey: AppConstants.UserDefaults.iCloudSettingsSyncLastAppliedAt)
        let service = makeService()
        service.setEnabled(true)

        service.push(now: Date(timeIntervalSince1970: 100))

        let data = try XCTUnwrap(store.storage[SettingsSyncService.payloadKey])
        let exportedAt = try SettingsBackupCoder().decode(data).exportedAt.timeIntervalSince1970
        XCTAssertGreaterThan(exportedAt, 500)
        XCTAssertEqual(
            defaults.double(forKey: AppConstants.UserDefaults.iCloudSettingsSyncLastAppliedAt),
            exportedAt)
    }

    func testFailedSynchronizationLeavesPushRetryable() throws {
        defaults.set(true, forKey: AppConstants.UserDefaults.discordPresenceEnabled)
        store.synchronizeResult = false
        let service = makeService()
        service.setEnabled(true)

        service.push(now: Date(timeIntervalSince1970: 100))
        store.synchronizeResult = true
        service.push(now: Date(timeIntervalSince1970: 200))

        XCTAssertEqual(store.writes, 2)
        XCTAssertEqual(
            defaults.double(forKey: AppConstants.UserDefaults.iCloudSettingsSyncLastAppliedAt), 200)
        let data = try XCTUnwrap(store.storage[SettingsSyncService.payloadKey])
        XCTAssertEqual(
            try SettingsBackupCoder().decode(data)
                .settings[AppConstants.UserDefaults.discordPresenceEnabled],
            .bool(true))
    }

    func testPullAppliesNewerCloudPayload() async throws {
        store.storage[SettingsSyncService.payloadKey] = try cloudPayload(
            exportedAt: Date(timeIntervalSince1970: 500), discordEnabled: true)
        let service = makeService()

        let applied = await service.pull()

        XCTAssertTrue(applied)
        XCTAssertTrue(defaults.bool(forKey: AppConstants.UserDefaults.discordPresenceEnabled))
        XCTAssertEqual(
            defaults.double(forKey: AppConstants.UserDefaults.iCloudSettingsSyncLastAppliedAt), 500)
    }

    func testFirstIncomingCopySavesLocalSettingsBeforeApplyAndKeepsThemAfterLaterPulls() async throws {
        let key = AppConstants.UserDefaults.discordPresenceEnabled
        defaults.set(true, forKey: key)
        let service = makeService()
        store.storage[SettingsSyncService.payloadKey] = try cloudPayload(
            exportedAt: Date(timeIntervalSince1970: 500), discordEnabled: false)
        let saved = expectation(
            forNotification: SettingsSyncService.recoveryBackupSavedNotification,
            object: service,
            notificationCenter: center)

        let applied = await service.pull()
        XCTAssertTrue(applied)
        await fulfillment(of: [saved], timeout: 1)
        XCTAssertFalse(defaults.bool(forKey: key))
        let originalData = try Data(contentsOf: recoveryBackupURL)
        let originalBackup = try backup.decode(originalData)
        XCTAssertEqual(originalBackup.settings[key], .bool(true))

        store.storage[SettingsSyncService.payloadKey] = try cloudPayload(
            exportedAt: Date(timeIntervalSince1970: 600), discordEnabled: true)
        let reapplied = await makeService().pull()
        XCTAssertTrue(reapplied)
        XCTAssertTrue(defaults.bool(forKey: key))
        XCTAssertEqual(try Data(contentsOf: recoveryBackupURL), originalData)
    }

    func testPullKeepsLocalSettingsIfRecoveryBackupCannotBeSaved() async throws {
        // A regular file occupying the parent path prevents a recovery write.
        try Data().write(to: recoveryBackupURL.deletingLastPathComponent())
        let keys = AppConstants.UserDefaults.self
        defaults.set(true, forKey: keys.discordPresenceEnabled)
        store.storage[SettingsSyncService.payloadKey] = try cloudPayload(
            exportedAt: Date(timeIntervalSince1970: 500), discordEnabled: false)
        let service = makeService(initialSyncDelay: .zero)

        service.setEnabled(true)
        // `#require`-style unwrap: a missing start-up pull must fail, not let
        // the assertions below pass before any pull ran.
        let startupPull = try XCTUnwrap(service.pullTask)
        await startupPull.value

        XCTAssertGreaterThan(store.reads, 0, "the start-up pull never read the cloud copy")
        XCTAssertTrue(service.isWaitingForRecoveryBackup)
        XCTAssertTrue(defaults.bool(forKey: keys.discordPresenceEnabled))
        XCTAssertEqual(defaults.double(forKey: keys.iCloudSettingsSyncLastAppliedAt), 0)
        XCTAssertEqual(store.writes, 0)

        try FileManager.default.removeItem(at: recoveryBackupURL.deletingLastPathComponent())
        center.post(name: store.externalChangeNotificationName, object: store)
        let retry = try XCTUnwrap(service.pullTask)
        XCTAssertNotEqual(retry, startupPull, "the iCloud change did not start a new pull")
        await retry.value

        XCTAssertFalse(defaults.bool(forKey: keys.discordPresenceEnabled))
        XCTAssertTrue(FileManager.default.fileExists(atPath: recoveryBackupURL.path))
        XCTAssertFalse(service.isWaitingForRecoveryBackup)
    }

    func testFailedRecoveryBackupCancelsAnAlreadyScheduledPush() async throws {
        try Data().write(to: recoveryBackupURL.deletingLastPathComponent())
        let keys = AppConstants.UserDefaults.self
        defaults.set(100.0, forKey: keys.iCloudSettingsSyncLastAppliedAt)
        let service = makeService(debounce: .seconds(60))
        defer { service.setEnabled(false) }
        service.setEnabled(true)
        // Every start-up holds pushes until the first reconcile; a direct push
        // ends that wait so the local change below can schedule one.
        service.push(now: Date(timeIntervalSince1970: 200))
        let baselineWrites = store.writes
        defaults.set(true, forKey: keys.discordPresenceEnabled)
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        let pending = try XCTUnwrap(service.pendingPush)

        let cloud = try cloudPayload(exportedAt: Date(timeIntervalSince1970: 500), discordEnabled: false)
        store.storage[SettingsSyncService.payloadKey] = cloud
        center.post(name: store.externalChangeNotificationName, object: store)
        let pull = try XCTUnwrap(service.pullTask)
        await pull.value

        XCTAssertTrue(service.isWaitingForRecoveryBackup)
        XCTAssertTrue(pending.isCancelled)
        XCTAssertNil(service.pendingPush)
        service.flush(now: Date(timeIntervalSince1970: 600))
        XCTAssertEqual(store.writes, baselineWrites)
        XCTAssertEqual(store.storage[SettingsSyncService.payloadKey], cloud)
    }

    /// A failed recovery copy must not stall sync until relaunch: each local
    /// change retries the blocked pull (never pushing over the newer cloud
    /// copy), and once the copy can be written the cloud applies and local
    /// pushes resume.
    func testLocalChangeRetriesPullBlockedByRecoveryBackup() async throws {
        try Data().write(to: recoveryBackupURL.deletingLastPathComponent())
        let keys = AppConstants.UserDefaults.self
        defaults.set(true, forKey: keys.discordPresenceEnabled)
        store.storage[SettingsSyncService.payloadKey] = try cloudPayload(
            exportedAt: Date(timeIntervalSince1970: 500), discordEnabled: false)
        // The 60 s re-check keeps the start-up task from retrying on its own.
        let service = makeService()
        defer { service.setEnabled(false) }

        service.setEnabled(true)
        let startupPull = try XCTUnwrap(service.pullTask)
        let blocked = await waitUntil { service.isWaitingForRecoveryBackup }
        XCTAssertTrue(blocked)

        // Still unwritable: the retry fails again, and nothing is pushed.
        defaults.set(true, forKey: keys.statsEnabled)
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        XCTAssertNil(service.pendingPush)
        let failedRetry = try XCTUnwrap(service.pullTask)
        guard failedRetry != startupPull else {
            return XCTFail("a local change did not retry the blocked pull")
        }
        await failedRetry.value
        XCTAssertTrue(service.isWaitingForRecoveryBackup)
        XCTAssertTrue(defaults.bool(forKey: keys.discordPresenceEnabled))
        XCTAssertEqual(store.writes, 0)

        // Writable again: the next local change applies the cloud copy.
        try FileManager.default.removeItem(at: recoveryBackupURL.deletingLastPathComponent())
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        let retry = try XCTUnwrap(service.pullTask)
        XCTAssertNotEqual(retry, failedRetry)
        await retry.value

        XCTAssertFalse(service.isWaitingForRecoveryBackup)
        XCTAssertFalse(defaults.bool(forKey: keys.discordPresenceEnabled))
        XCTAssertTrue(FileManager.default.fileExists(atPath: recoveryBackupURL.path))
        XCTAssertEqual(defaults.double(forKey: keys.iCloudSettingsSyncLastAppliedAt), 500)
        XCTAssertEqual(store.writes, 0)

        // Pushes resume for later local changes.
        defaults.set(true, forKey: keys.discordPresenceEnabled)
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        let push = try XCTUnwrap(service.pendingPush)
        await push.value
        XCTAssertEqual(store.writes, 1)
    }

    func testPullIgnoresOlderCloudPayload() async throws {
        defaults.set(1_000.0, forKey: AppConstants.UserDefaults.iCloudSettingsSyncLastAppliedAt)
        store.storage[SettingsSyncService.payloadKey] = try cloudPayload(
            exportedAt: Date(timeIntervalSince1970: 500), discordEnabled: true)
        let service = makeService()

        let applied = await service.pull()

        XCTAssertFalse(applied)
        XCTAssertFalse(defaults.bool(forKey: AppConstants.UserDefaults.discordPresenceEnabled))
    }

    func testOwnPushIsNotReappliedOnPull() async {
        let service = makeService()
        service.setEnabled(true)
        service.push(now: Date(timeIntervalSince1970: 100))
        let applied = await service.pull()
        XCTAssertFalse(applied)
    }

    func testLocalChangeSchedulesPush() async throws {
        let service = makeService()
        service.setEnabled(true)
        // Drain the start-up pull so the write counter is stable.
        await Task.yield()
        service.push(now: Date(timeIntervalSince1970: 100))
        let writes = store.writes

        defaults.set(true, forKey: AppConstants.UserDefaults.discordPresenceEnabled)
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        await service.pendingPush?.value

        XCTAssertEqual(store.writes, writes + 1)
    }

    func testExternalChangeTriggersPull() async throws {
        let service = makeService()
        service.setEnabled(true)
        store.storage[SettingsSyncService.payloadKey] = try cloudPayload(
            exportedAt: Date.distantFuture, discordEnabled: true)

        center.post(name: store.externalChangeNotificationName, object: store)
        // The observer hops through a Task, so poll for the observable result.
        let applied = await waitUntil(timeout: .seconds(2)) {
            defaults.bool(forKey: AppConstants.UserDefaults.discordPresenceEnabled)
        }

        XCTAssertTrue(applied)
    }

    func testDelayedStartupPayloadIsAppliedWithoutOverwritingCloud() async throws {
        // A long re-check keeps the start-up task parked after its first pull,
        // so the only reconcile below is the delayed payload's notification.
        let service = makeService(initialSyncDelay: .seconds(60))
        defer { service.setEnabled(false) }
        service.setEnabled(true)
        let startupPull = try XCTUnwrap(service.pullTask)
        // Ordering: the start-up pull must have read the (still empty) store
        // before the local change, or this test proves nothing.
        let firstPullRan = await waitUntil { store.reads > 0 }
        XCTAssertTrue(firstPullRan, "the start-up pull never read the store")

        defaults.set(true, forKey: AppConstants.UserDefaults.statsEnabled)
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        XCTAssertNil(service.pendingPush, "a local change pushed before iCloud delivered its copy")

        store.storage[SettingsSyncService.payloadKey] = try cloudPayload(
            exportedAt: Date.distantFuture, discordEnabled: true)

        center.post(name: store.externalChangeNotificationName, object: store)
        let delivered = try XCTUnwrap(service.pullTask)
        XCTAssertNotEqual(delivered, startupPull)
        await delivered.value

        XCTAssertNil(service.pendingPush)
        XCTAssertEqual(store.writes, 0)
        XCTAssertTrue(defaults.bool(forKey: AppConstants.UserDefaults.discordPresenceEnabled))
    }

    func testOlderExternalPayloadReassertsCurrentLocalSettings() async throws {
        defaults.set(true, forKey: AppConstants.UserDefaults.discordPresenceEnabled)
        let service = makeService()
        service.setEnabled(true)
        service.push(now: Date(timeIntervalSince1970: 100))
        store.storage[SettingsSyncService.payloadKey] = try cloudPayload(
            exportedAt: Date(timeIntervalSince1970: 50), discordEnabled: false)

        center.post(name: store.externalChangeNotificationName, object: store)
        await service.pullTask?.value

        XCTAssertEqual(store.writes, 2)
        let data = try XCTUnwrap(store.storage[SettingsSyncService.payloadKey])
        XCTAssertEqual(
            try SettingsBackupCoder().decode(data)
                .settings[AppConstants.UserDefaults.discordPresenceEnabled],
            .bool(true))
    }

    // MARK: Local sharing settings

    /// Encoded cloud payload carrying a portable key plus machine-specific ones
    /// (server switches, a port, the update channel).
    private func cloudPayloadWithLocalSharing(exportedAt: Date) throws -> Data {
        let keys = AppConstants.UserDefaults.self
        let payload = SettingsBackup(
            format: SettingsBackup.currentFormat,
            schemaVersion: SettingsBackup.currentSchemaVersion,
            appVersion: "1.0.0",
            appBuild: "1",
            exportedAt: exportedAt,
            settings: [
                keys.discordPresenceEnabled: .bool(true),
                keys.websocketEnabled: .bool(true),
                keys.widgetHTTPEnabled: .bool(true),
                keys.websocketServerPort: .int(9_123),
                keys.updateChannel: .string("nightly"),
                keys.historyRetentionDays: .int(7)
            ],
            integrations: .init(twitch: nil)
        )
        return try SettingsBackupCoder().encode(payload)
    }

    /// A pull skips local sharing settings and retention values still carried
    /// by older backups.
    func testPullLeavesLocalSharingAndLegacyRetentionSettingsAlone() async throws {
        let keys = AppConstants.UserDefaults.self
        defaults.set(90, forKey: keys.historyRetentionDays)
        store.storage[SettingsSyncService.payloadKey] = try cloudPayloadWithLocalSharing(
            exportedAt: Date(timeIntervalSince1970: 500))
        let service = makeService()

        let applied = await service.pull()

        XCTAssertTrue(applied)
        XCTAssertTrue(defaults.bool(forKey: keys.discordPresenceEnabled))
        XCTAssertNil(defaults.object(forKey: keys.websocketEnabled))
        XCTAssertNil(defaults.object(forKey: keys.widgetHTTPEnabled))
        XCTAssertNil(defaults.object(forKey: keys.websocketServerPort))
        XCTAssertNil(defaults.object(forKey: keys.updateChannel))
        XCTAssertEqual(defaults.integer(forKey: keys.historyRetentionDays), 90)
    }

    /// Settings that only differ in local sharing keys are not a change worth
    /// pushing, so two Macs with different servers don't upload back and forth.
    func testLocalSharingDifferencesDoNotTriggerPush() async throws {
        store.storage[SettingsSyncService.payloadKey] = try cloudPayloadWithLocalSharing(
            exportedAt: Date(timeIntervalSince1970: 500))
        let service = makeService()
        service.setEnabled(true)
        await service.pullTask?.value
        let writes = store.writes

        service.push(now: Date(timeIntervalSince1970: 1_000))
        center.post(name: store.externalChangeNotificationName, object: store)
        await service.pullTask?.value

        XCTAssertEqual(store.writes, writes)
    }

    // MARK: Flush on quit

    func testFlushPushesPendingChanges() throws {
        // A long debounce keeps the scheduled push parked, like a quit that
        // lands inside the debounce window.
        let service = makeService(debounce: .seconds(60))
        service.setEnabled(true)
        service.push(now: Date(timeIntervalSince1970: 100))
        let writes = store.writes

        defaults.set(true, forKey: AppConstants.UserDefaults.discordPresenceEnabled)
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        XCTAssertNotNil(service.pendingPush)

        service.flush(now: Date(timeIntervalSince1970: 200))

        XCTAssertNil(service.pendingPush)
        XCTAssertEqual(store.writes, writes + 1)
        let data = try XCTUnwrap(store.storage[SettingsSyncService.payloadKey])
        XCTAssertEqual(
            try SettingsBackupCoder().decode(data)
                .settings[AppConstants.UserDefaults.discordPresenceEnabled],
            .bool(true))
    }

    func testFlushWithoutPendingChangeDoesNotWrite() {
        let service = makeService(debounce: .seconds(60))
        service.setEnabled(true)

        service.flush(now: Date(timeIntervalSince1970: 200))

        XCTAssertEqual(store.writes, 0)
    }

    func testFlushWhenDisabledNeverWrites() {
        let service = makeService(debounce: .seconds(60))
        service.flush(now: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(store.writes, 0)
    }
}

// MARK: - Relaunch after a previous sync

/// A Mac that synced before relaunches with a non-zero watermark and a possibly
/// stale key-value cache; these pin that it never pushes that copy back up.
/// Kept in an extension so the class body stays under SwiftLint's length limit.
extension SettingsSyncServiceTests {

    /// A Mac that synced before still waits for iCloud's copy at launch: its
    /// key-value cache can hold the old blob while a newer one is in flight.
    func testRelaunchAfterSyncWaitsForCloudBeforePushing() async throws {
        defaults.set(500.0, forKey: AppConstants.UserDefaults.iCloudSettingsSyncLastAppliedAt)
        store.storage[SettingsSyncService.payloadKey] = try cloudPayload(
            exportedAt: Date(timeIntervalSince1970: 500), discordEnabled: false)
        let service = makeService(initialSyncDelay: .seconds(60))
        defer { service.setEnabled(false) }
        service.setEnabled(true)
        let firstPullRan = await waitUntil { store.reads > 0 }
        XCTAssertTrue(firstPullRan, "the start-up pull never read the store")

        // Launch always writes the crash flag, a runtime-only key.
        defaults.set(false, forKey: AppConstants.UserDefaults.lastLaunchCrashed)
        center.post(name: UserDefaults.didChangeNotification, object: defaults)

        XCTAssertNil(service.pendingPush, "a launch-time defaults write pushed before iCloud delivered")
        XCTAssertEqual(store.writes, 0)
    }

    /// After the start-up re-check finds the cloud copy equal to local, later
    /// runtime-only churn must not re-upload it with a fresh stamp.
    func testUnchangedCloudAtStartupIsNotReuploadedOnLaterChurn() async throws {
        defaults.set(500.0, forKey: AppConstants.UserDefaults.iCloudSettingsSyncLastAppliedAt)
        store.storage[SettingsSyncService.payloadKey] = try backup.makeBackupData(
            exportedAt: Date(timeIntervalSince1970: 500))
        let service = makeService(initialSyncDelay: .zero)
        defer { service.setEnabled(false) }
        service.setEnabled(true)
        let startupPull = try XCTUnwrap(service.pullTask)
        await startupPull.value

        defaults.set(true, forKey: AppConstants.UserDefaults.lastLaunchCrashed)
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        // The gate must be open by now, or this test proves nothing.
        let push = try XCTUnwrap(service.pendingPush, "the start-up reconcile never ended the wait")
        await push.value

        XCTAssertEqual(store.writes, 0)
    }

    /// A synced setting changed while start-up still waits for iCloud schedules no push, so a
    /// quit in that window must reconcile it on `flush()` instead of dropping the edit.
    func testFlushDuringStartupWaitPushesHeldLocalChange() async throws {
        defaults.set(500.0, forKey: AppConstants.UserDefaults.iCloudSettingsSyncLastAppliedAt)
        store.storage[SettingsSyncService.payloadKey] = try backup.makeBackupData(
            exportedAt: Date(timeIntervalSince1970: 500))
        let service = makeService(initialSyncDelay: .seconds(60))
        defer { service.setEnabled(false) }
        service.setEnabled(true)
        let firstPullRan = await waitUntil { store.reads > 0 }
        XCTAssertTrue(firstPullRan, "the start-up pull never read the store")

        defaults.set(true, forKey: AppConstants.UserDefaults.discordPresenceEnabled)
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        XCTAssertNil(service.pendingPush)

        service.flush(now: Date(timeIntervalSince1970: 600))

        XCTAssertEqual(store.writes, 1)
        let data = try XCTUnwrap(store.storage[SettingsSyncService.payloadKey])
        XCTAssertEqual(
            try SettingsBackupCoder().decode(data)
                .settings[AppConstants.UserDefaults.discordPresenceEnabled],
            .bool(true))
    }

    /// The quit-time reconcile only uploads a real synced-setting change: the launch crash flag
    /// alone, with the cached cloud copy equal to local, writes nothing.
    func testFlushDuringStartupWaitIgnoresRuntimeOnlyChange() async throws {
        defaults.set(500.0, forKey: AppConstants.UserDefaults.iCloudSettingsSyncLastAppliedAt)
        store.storage[SettingsSyncService.payloadKey] = try backup.makeBackupData(
            exportedAt: Date(timeIntervalSince1970: 500))
        let service = makeService(initialSyncDelay: .seconds(60))
        defer { service.setEnabled(false) }
        service.setEnabled(true)
        let firstPullRan = await waitUntil { store.reads > 0 }
        XCTAssertTrue(firstPullRan, "the start-up pull never read the store")

        defaults.set(true, forKey: AppConstants.UserDefaults.lastLaunchCrashed)
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        service.flush(now: Date(timeIntervalSince1970: 600))

        XCTAssertEqual(store.writes, 0)
    }
}
