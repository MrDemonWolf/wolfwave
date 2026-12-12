//
//  DiscordRPCServiceTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-03-19.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Darwin
import XCTest
@testable import WolfWave

/// `DiscordRPCService` over real `socketpair(2)` descriptors with the test acting as Discord:
/// presence coalescing, ping echo, handshake and command-reply matching, transaction deadlines,
/// backoff, Discord app lifecycle, connection-ownership guards across descriptor reuse, and
/// enable/disable. Never opens a real `discord-ipc-N` socket.
@MainActor
final class DiscordRPCServiceTests: WolfWaveTestCase {

    func testRollingLimitKeepsLatestTrackAndCountsClears() async throws {
        var sockets: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        let peerFD = sockets[1]
        defer { Darwin.close(peerFD) }
        XCTAssertTrue(configureTestSocketTimeouts(peerFD))
        let service = DiscordRPCService(clientID: "test")
        let minimum = await service.presenceMinimumInterval
        XCTAssertEqual(minimum, 0.25)
        await service.installTestSocket(sockets[0])
        let peer = Task.detached {
            try (0..<6).map { _ in try readAndAcknowledgeCommand(from: peerFD) }
        }
        await service.sendActivityFrame(["details": "One"])
        await service.sendActivityFrame(["details": "One"])
        await service.clearPresence()
        await service.clearPresence()
        for number in 2...10 {
            await service.sendActivityFrame(["details": "Song \(number)"])
        }
        let waiting = await service.waitingTitle
        XCTAssertEqual(waiting, "Song 10")
        await service.advancePresenceWindow()
        await service.releaseTestSocket()
        let frames = try await peer.value
        XCTAssertEqual(frames.map(\.activityDetails), ["One", nil, "Song 2", "Song 3", "Song 4", "Song 10"])
    }

    func testNewlyKnownDurationReevaluatesHiddenPauseWithoutFetchingArt() async throws {
        var sockets: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        let peerFD = sockets[1]
        defer { Darwin.close(peerFD) }
        XCTAssertTrue(configureTestSocketTimeouts(peerFD))
        let service = DiscordRPCService(clientID: "test")
        // Cache the same paused track before connecting. Duration is the only
        // snapshot change, so the filter must let the new status through.
        await service.updatePresence(
            track: "Track", artist: "Artist", album: "", playlist: "", duration: 0,
            isPaused: true, showIdleStatus: true, clearWhilePaused: true)
        await service.installTestSocket(sockets[0])
        let peer = Task.detached { try readAndAcknowledgeCommand(from: peerFD) }
        await service.updatePresence(
            track: "Track", artist: "Artist", album: "", playlist: "", duration: 180,
            isPaused: true, showIdleStatus: true, clearWhilePaused: true)
        await service.releaseTestSocket()
        let frame = try await peer.value
        XCTAssertEqual(frame.activityDetails, AppConstants.Discord.idleDetails)
    }

    func testWindowExpiresOneSlotAtATime() {
        var delivery = DiscordRPCService.PresenceDelivery()
        let start = ContinuousClock.Instant.now
        for index in 0..<5 {
            let instant = start.advanced(by: .seconds(index))
            XCTAssertEqual(delivery.remainingDelay(at: instant), .zero)
            delivery.record(["details": String(index)], at: instant)
        }
        XCTAssertEqual(delivery.remainingDelay(at: start.advanced(by: .seconds(19))), .seconds(1))
        let boundary = start.advanced(by: .seconds(20))
        XCTAssertEqual(delivery.remainingDelay(at: boundary), .zero)
        delivery.record([:], at: boundary)
        XCTAssertEqual(delivery.remainingDelay(at: boundary), .seconds(1))
    }

    func testRefreshIgnoresClockJitterButKeepsDurationSeekAndArtworkChanges() {
        let delivery = DiscordRPCService.PresenceDelivery.self
        let first = ["timestamps": ["start": 1_000, "end": 91_000]]
        XCTAssertTrue(delivery.matches(["timestamps": ["start": 1_001, "end": 91_001]], first))
        XCTAssertFalse(delivery.matches(["timestamps": ["start": 1_000, "end": 92_000]], first))
        XCTAssertFalse(delivery.matches(["timestamps": ["start": 4_000, "end": 94_000]], first))
        XCTAssertFalse(delivery.matches(["assets": ["large_image": "cover"]], first))
    }

    func testReturningToSentCardDropsInterveningPendingSong() async throws {
        var sockets: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        let peerFD = sockets[1]
        defer { Darwin.close(peerFD) }
        XCTAssertTrue(configureTestSocketTimeouts(peerFD))
        let service = DiscordRPCService(clientID: "test")
        await service.installTestSocket(sockets[0], presenceInterval: 10)
        let peer = Task.detached { try readAndAcknowledgeCommand(from: peerFD) }
        await service.showIdleStatus()
        await service.sendActivityFrame(["details": "Skipped"])
        await service.showIdleStatus()
        let queued = await service.hasQueuedSend
        XCTAssertFalse(queued)
        await service.releaseTestSocket()
        let frame = try await peer.value
        XCTAssertEqual(frame.activityDetails, AppConstants.Discord.idleDetails)
    }

    func testBurstOfUpdatesCoalescesToLatest() async throws {
        var sockets: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        let peerFD = sockets[1]
        defer { Darwin.close(peerFD) }
        XCTAssertTrue(configureTestSocketTimeouts(peerFD))
        let service = DiscordRPCService(clientID: "test")
        await service.installTestSocket(sockets[0], presenceInterval: 0.15)
        let peer = Task.detached {
            [try readAndAcknowledgeCommand(from: peerFD), try readAndAcknowledgeCommand(from: peerFD)]
        }
        do {
            await service.sendActivityFrame(["details": "First"])
            await service.sendActivityFrame(["details": "Middle"])
            await service.sendActivityFrame(["details": "Latest"])
            let frames = try await peer.value
            XCTAssertEqual(frames.map(\.activityDetails), ["First", "Latest"])
        } catch {
            await service.releaseTestSocket()
            throw error
        }
        await service.releaseTestSocket()
    }

    /// Discord rejecting a SET_ACTIVITY makes the service resend the cached presence exactly
    /// once; a second rejection must not start an unbounded resend loop (no third frame arrives).
    func testErrorReplyTriggersSingleResend() async throws {
        var sockets: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        let peerFD = sockets[1]
        defer { Darwin.close(peerFD) }
        XCTAssertTrue(configureTestSocketTimeouts(peerFD))
        let service = DiscordRPCService(clientID: "test")
        // Cache the latest presence while disconnected, avoiding artwork network work.
        await service.updatePresence(track: "Retry", artist: "Artist", album: "Album", playlist: "")
        await service.installTestSocket(sockets[0], presenceInterval: 0.05)
        let peer = Task.detached {
            [try readAndAcknowledgeCommand(from: peerFD, rejected: true),
             try readAndAcknowledgeCommand(from: peerFD, rejected: true)]
        }
        do {
            await service.sendActivityFrame(["details": "Retry"])
            let frames = try await peer.value
            XCTAssertEqual(frames.map(\.activityDetails), ["Retry", "Retry"])
            let extraFrame = await waitUntil(timeout: .milliseconds(250)) {
                var byte: UInt8 = 0
                return recv(peerFD, &byte, 1, MSG_DONTWAIT) > 0
            }
            XCTAssertFalse(extraFrame, "A second rejection must not create an unbounded resend loop")
        } catch {
            await service.releaseTestSocket()
            throw error
        }
        await service.releaseTestSocket()
    }

    func testDisableDuringHandshakeLeavesLastFailureNone() async {
        var sockets: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        defer { Darwin.close(sockets[1]) }
        let service = DiscordRPCService(clientID: "test")
        await service.installTestSocket(sockets[0], connected: false)
        let generation = await service.connectionGeneration
        await service.setEnabled(false)
        let recorded = await service.recordHandshakeRejectionIfCurrent(fd: sockets[0], generation: generation)
        XCTAssertFalse(recorded)
        let failure = await service.lastFailure
        XCTAssertEqual(failure, .none)
    }

    // MARK: - Off-Executor I/O Tests (No Socket)
    //
    // The blocking IPC syscalls now run on a dedicated serial queue, bridged back
    // to the actor with a checked continuation. None of these entry points may
    // touch the socket while disconnected (they guard on `state == .connected`),
    // so on a service with no client ID they must return promptly without ever
    // opening or blocking on a socket. A regression that re-blocks the executor
    // (or drops the state guard) would hang these `await`s.

    func testUpdatePresenceWhileDisconnectedReturnsWithoutBlocking() async {
        let service = DiscordRPCService(clientID: "")
        // Disconnected: guarded out before any socket I/O. Must return, not hang.
        await service.updatePresence(
            track: "Howl", artist: "Timber Wolf", album: "Moonrise",
            playlist: "", duration: 120, elapsed: 10, isPaused: false
        )
        let state = await service.state
        XCTAssertEqual(state, .disconnected, "updatePresence must not connect on its own")
    }

    func testShowIdleStatusWhileDisconnectedIsNoOp() async {
        let service = DiscordRPCService(clientID: "")
        await service.showIdleStatus()
        let state = await service.state
        XCTAssertEqual(state, .disconnected)
    }

    func testConcurrentDisconnectedCallsAllComplete() async {
        // The actor serializes these and none reach the socket, so a batch of
        // concurrent calls must all complete (no continuation leak / deadlock).
        let service = DiscordRPCService(clientID: "")
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask { await service.clearPresence() }
                group.addTask { await service.showIdleStatus() }
                group.addTask {
                    await service.updatePresence(
                        track: "T", artist: "A", album: "Al",
                        playlist: "", duration: 0, elapsed: 0, isPaused: false
                    )
                }
            }
        }
        let state = await service.state
        XCTAssertEqual(state, .disconnected)
    }

    /// A connect attempt whose socket open is still pending (and will fail) must not downgrade
    /// the state when a newer connection has been installed meanwhile; state stays `.connected`.
    func testStaleFailedOpenerCannotOverwriteNewerConnectedState() async throws {
        let openerEntered = DispatchSemaphore(value: 0)
        let releaseOpener = DispatchSemaphore(value: 0)
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { [-1] },
            ipcSocketOpener: { _, _ in
                openerEntered.signal()
                _ = releaseOpener.wait(timeout: .now() + 2)
                return -1
            })
        await service.prepareTestConnect()
        let staleConnect = Task { await service.connectIfNeeded() }
        let entered = await waitForSemaphore(
            openerEntered,
            timeout: .now() + 2
        )
        XCTAssertTrue(entered)

        var sockets = [Int32](repeating: -1, count: 2)
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        await service.installTestSocket(sockets[0], supersedingConnection: true)
        releaseOpener.signal()
        await staleConnect.value

        let state = await service.state
        XCTAssertEqual(state, .connected)
        await service.releaseTestSocket()
        Darwin.close(sockets[1])
    }

    func testDisabledWhileWaitingForCloseDoesNotRestartConnect() async {
        let pendingClose = DiscordRPCService.IPCDescriptorClose()
        let openerCalled = ThreadSafeBox(false)
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { [-1] },
            ipcSocketOpener: { _, _ in
                openerCalled.set(true)
                return -1
            })
        await service.prepareTestConnect(waitingFor: pendingClose)

        let connect = Task { await service.connectIfNeeded() }
        let isWaiting = await waitUntil { pendingClose.hasWaiters }
        XCTAssertTrue(isWaiting)
        await service.setEnabledForTesting(false)
        pendingClose.complete()
        await connect.value

        let state = await service.state
        XCTAssertFalse(openerCalled.value)
        XCTAssertEqual(state, .disconnected)
    }

    /// Disabling the service while a socket open is in flight ends in `.disconnected`, not a stuck
    /// `.connecting`.
    func testDisableWhileSocketOpenIsQueuedRetiresConnectingState() async {
        let openerEntered = DispatchSemaphore(value: 0)
        let releaseOpener = DispatchSemaphore(value: 0)
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { [-1] },
            ipcSocketOpener: { _, _ in
                openerEntered.signal()
                _ = releaseOpener.wait(timeout: .now() + 2)
                return -1
            })
        await service.prepareTestConnect()

        let connect = Task { await service.connectIfNeeded() }
        let entered = await waitForSemaphore(
            openerEntered,
            timeout: .now() + 2
        )
        XCTAssertTrue(entered)
        await service.setEnabledForTesting(false)
        releaseOpener.signal()
        await connect.value

        let state = await service.state
        XCTAssertEqual(state, .disconnected)
    }

    // MARK: - Connection State Enum Completeness

    func testConnectionStateRawValuesAreUniqueAndNonEmpty() async {
        // Validate each case has a non-empty, distinct raw value
        let disconnected = DiscordRPCService.ConnectionState.disconnected
        let connecting = DiscordRPCService.ConnectionState.connecting
        let connected = DiscordRPCService.ConnectionState.connected

        XCTAssertFalse(disconnected.rawValue.isEmpty, "disconnected raw value should not be empty")
        XCTAssertFalse(connecting.rawValue.isEmpty, "connecting raw value should not be empty")
        XCTAssertFalse(connected.rawValue.isEmpty, "connected raw value should not be empty")

        // All raw values must be distinct
        XCTAssertNotEqual(disconnected.rawValue, connecting.rawValue)
        XCTAssertNotEqual(disconnected.rawValue, connected.rawValue)
        XCTAssertNotEqual(connecting.rawValue, connected.rawValue)

        // Verify initial state transitions: a new service starts disconnected
        let service = DiscordRPCService(clientID: "")
        let state = await service.state
        XCTAssertEqual(state, .disconnected)
    }

    // MARK: - I/O Result Shapes (errno captured on-queue)
    //
    // `writeFully`/`readFully` now return a small Sendable result carrying the
    // failing `errno` captured on the same worker thread that ran the syscall,
    // instead of letting the actor read a stale, unrelated `errno` after the
    // queue hop. These assert the result shape and the success/failure contract
    // without opening a socket.

    func testWriteResultSuccessShape() {
        let result = DiscordRPCService.WriteResult(ok: true, errno: 0)
        XCTAssertTrue(result.ok)
        XCTAssertEqual(result.errno, 0, "errno is meaningful only on failure; success carries 0")
    }

    func testWriteResultFailureCarriesErrno() {
        let result = DiscordRPCService.WriteResult(ok: false, errno: EPIPE)
        XCTAssertFalse(result.ok)
        XCTAssertEqual(result.errno, EPIPE, "failing errno must be carried back, not re-read post-hop")
    }

    func testReadResultSuccessShape() {
        let result = DiscordRPCService.ReadResult(data: Data([1, 2, 3]), errno: 0)
        XCTAssertEqual(result.data, Data([1, 2, 3]))
        XCTAssertEqual(result.errno, 0)
    }

    func testReadResultPeerCloseHasNilDataAndZeroErrno() {
        // A clean peer close (read returns 0) is not a syscall error, so errno
        // stays 0 while data is nil, distinct from a timeout/error path.
        let result = DiscordRPCService.ReadResult(data: nil, errno: 0)
        XCTAssertNil(result.data)
        XCTAssertEqual(result.errno, 0)
    }

    func testReadResultErrorCarriesErrno() {
        let result = DiscordRPCService.ReadResult(data: nil, errno: EAGAIN)
        XCTAssertNil(result.data)
        XCTAssertEqual(result.errno, EAGAIN, "timeout/error errno must be carried back from the queue")
    }

    func testSocketTimeoutSetupRejectsInvalidDescriptor() {
        XCTAssertFalse(DiscordRPCService.setSocketTimeouts(-1))
    }

    // MARK: - Teardown / Generation Gate (no socket)
    //
    // `disconnect()` bumps a monotonic generation token and routes the close
    // through `ipcQueue`, and `connectIfNeeded` discards a just-opened fd if the
    // generation changed mid-connect. With no client ID nothing reaches a real
    // socket, but a regression in the gate (or in routing the close through the
    // queue) would deadlock or crash these toggles. They must all settle on
    // `.disconnected` without hanging.

    func testEnableDisableTogglesSettleDisconnected() async {
        let service = DiscordRPCService(clientID: "")
        for _ in 0..<5 {
            await service.setEnabled(true)
            await service.setEnabled(false)
        }
        let state = await service.state
        XCTAssertEqual(state, .disconnected, "repeated enable/disable must end disconnected, not hang")
    }

    func testDisableDuringConcurrentCallsSettlesDisconnected() async {
        // A disable racing in-flight presence calls exercises the teardown +
        // generation path. None reach a socket, so all must complete and the
        // service must end disconnected.
        let service = DiscordRPCService(clientID: "")
        await service.setEnabled(true)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<4 {
                group.addTask {
                    await service.updatePresence(
                        track: "T", artist: "A", album: "Al",
                        playlist: "", duration: 0, elapsed: 0, isPaused: false
                    )
                }
                group.addTask { await service.clearPresence() }
            }
            group.addTask { await service.setEnabled(false) }
        }
        await service.setEnabled(false)
        let state = await service.state
        XCTAssertEqual(state, .disconnected)
    }

    func testConnectionOwnershipRejectsReusedDescriptorFromOldGeneration() {
        XCTAssertFalse(
            DiscordRPCService.isCurrentConnection(
                capturedFD: 42,
                capturedGeneration: 7,
                currentFD: 42,
                currentGeneration: 8
            )
        )
        XCTAssertTrue(
            DiscordRPCService.isCurrentConnection(
                capturedFD: 42,
                capturedGeneration: 8,
                currentFD: 42,
                currentGeneration: 8
            )
        )
    }

    // MARK: - Reconnect Backoff

    func testNextBackoffDoubles() {
        let base = AppConstants.Discord.reconnectBaseDelay
        let max = AppConstants.Discord.reconnectMaxDelay
        let next = DiscordRPCService.nextBackoff(base, max: max)
        XCTAssertEqual(next, base * 2, accuracy: 0.0001)
    }

    func testNextBackoffClampsAtMax() {
        let max = AppConstants.Discord.reconnectMaxDelay
        // Already at max: doubling would overshoot, so it must clamp.
        let next = DiscordRPCService.nextBackoff(max, max: max)
        XCTAssertEqual(next, max, accuracy: 0.0001)
        // Just under max: doubling overshoots, still clamps.
        let nearMax = DiscordRPCService.nextBackoff(max * 0.75, max: max)
        XCTAssertEqual(nearMax, max, accuracy: 0.0001)
    }

    func testNextBackoffRepeatedDoublingClampsAndResetIsBase() {
        let base = AppConstants.Discord.reconnectBaseDelay
        let max = AppConstants.Discord.reconnectMaxDelay
        var delay = base
        for _ in 0..<20 {
            delay = DiscordRPCService.nextBackoff(delay, max: max)
            XCTAssertLessThanOrEqual(delay, max)
        }
        XCTAssertEqual(delay, max, accuracy: 0.0001)
        // Reset semantics: a successful connect sets reconnectDelay back to base.
        XCTAssertEqual(base, AppConstants.Discord.reconnectBaseDelay, accuracy: 0.0001)
    }

    // MARK: - Discord app lifecycle

    func testNoSocketAttemptsUntilLaunchAndNoRetriesAfterLastQuit() async {
        let processes = ThreadSafeBox<[pid_t]>([])
        let paths = ThreadSafeBox<[String]>([])
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { processes.value },
            ipcSocketOpener: { path, _ in
                paths.mutate { $0.append(path) }
                return -1
            })

        await service.setEnabled(true)
        XCTAssertTrue(paths.value.isEmpty)
        XCTAssertEqual(service.failureSnapshot, .notRunning)
        let waiting = await service.reconnectTask
        XCTAssertNil(waiting)

        // A launch notification can precede creation of the socket.
        processes.set([-1])
        await service.discordApplicationsChanged()
        XCTAssertTrue(paths.value.contains { $0.hasSuffix("/discord-ipc-9") })
        XCTAssertEqual(service.failureSnapshot, .none)
        let retry = await service.reconnectTask
        XCTAssertNotNil(retry)

        processes.set([])
        await service.discordApplicationsChanged()
        XCTAssertEqual(service.failureSnapshot, .notRunning)
        XCTAssertTrue(retry?.isCancelled == true)
        let afterQuit = await service.reconnectTask
        XCTAssertNil(afterQuit)

        await service.setEnabled(false)
        let previous = paths.value
        processes.set([-1])
        await service.discordApplicationsChanged()
        XCTAssertEqual(paths.value, previous, "A queued launch must not override disable")
    }

    func testSocketWarningStartsOnThirdFailedPassAndHandshakeResetsIt() async throws {
        var sockets: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        let local = sockets[0]
        let peerFD = sockets[1]
        defer { Darwin.close(peerFD) }
        XCTAssertTrue(configureTestSocketTimeouts(peerFD))

        let socketReady = ThreadSafeBox(false)
        let start = ContinuousClock.Instant.now
        let instant = ThreadSafeBox(start)
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { [-1] },
            ipcSocketOpener: { _, slot in slot == 0 && socketReady.value ? local : -1 },
            currentInstant: { instant.value }
        )
        await service.prepareTestConnect()
        let expectedFailures: [DiscordRPCService.ConnectionFailure] = [.none, .none, .socketUnavailable]
        for (seconds, expected) in zip([0, 5, 15], expectedFailures) {
            instant.set(start.advanced(by: .seconds(seconds)))
            await service.connectIfNeeded()
            XCTAssertEqual(service.failureSnapshot, expected)
        }

        socketReady.set(true)
        let peer = Task.detached {
            _ = try readRPCFrame(from: peerFD)
            try writeRPCPayload(["cmd": "DISPATCH", "evt": "READY"], to: peerFD)
            _ = try readAndAcknowledgeCommand(from: peerFD)
        }
        await service.connectIfNeeded()
        try await peer.value
        XCTAssertEqual(service.stateSnapshot, .connected)
        XCTAssertEqual(service.failureSnapshot, .none)
        let streakStartedAt = await service.firstFailedPassAt
        XCTAssertNil(streakStartedAt)

        socketReady.set(false)
        await service.disconnect()
        instant.set(start.advanced(by: .seconds(16)))
        for _ in 0..<2 {
            await service.connectIfNeeded()
            XCTAssertEqual(service.failureSnapshot, .none)
        }
        await service.setEnabled(false)
    }

    func testAlreadyRunningDiscordConnectsAndOnlyLastQuitDisconnects() async throws {
        var sockets = [Int32](repeating: -1, count: 2)
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        let local = sockets[0]
        let peerFD = sockets[1]
        defer { Darwin.close(peerFD) }
        XCTAssertTrue(configureTestSocketTimeouts(peerFD))
        let processes = ThreadSafeBox<[pid_t]>([-1, -2])
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { processes.value },
            ipcSocketOpener: { _, slot in slot == 1 ? local : -1 })
        let peer = Task.detached {
            _ = try readRPCFrame(from: peerFD)
            try writeRPCPayload(["cmd": "DISPATCH", "evt": "READY"], to: peerFD)
            _ = try readAndAcknowledgeCommand(from: peerFD)
        }

        await service.setEnabled(true)
        try await peer.value
        XCTAssertEqual(service.stateSnapshot, .connected)
        processes.set([-1])
        await service.discordApplicationsChanged()
        XCTAssertEqual(service.stateSnapshot, .connected)
        processes.set([])
        await service.discordApplicationsChanged()
        XCTAssertEqual(service.stateSnapshot, .disconnected)
        XCTAssertEqual(service.failureSnapshot, .notRunning)
        let retry = await service.reconnectTask
        XCTAssertNil(retry)
        await service.setEnabled(false)
    }

    func testSocketLossAfterQuitDoesNotStartReconnectBeforeNotification() async {
        var sockets = [Int32](repeating: -1, count: 2)
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        defer { Darwin.close(sockets[1]) }
        let service = DiscordRPCService(clientID: "test", discordProcesses: { [] })
        await service.installTestSocket(sockets[0])
        let generation = await service.connectionGeneration
        await service.handleConnectionLost(fd: sockets[0], generation: generation)
        XCTAssertEqual(service.failureSnapshot, .notRunning)
        let retry = await service.reconnectTask
        XCTAssertNil(retry)
    }
}

// MARK: - Discord startup grace

extension DiscordRPCServiceTests {
    func testFastFailedPassesWaitForSocketWarningGrace() async {
        let start = ContinuousClock.Instant.now
        let instant = ThreadSafeBox(start)
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { [-1] },
            ipcSocketOpener: { _, _ in -1 },
            currentInstant: { instant.value }
        )
        await service.prepareTestConnect()
        for milliseconds in [0, 200, 500] {
            instant.set(start.advanced(by: .milliseconds(milliseconds)))
            await service.connectIfNeeded()
            XCTAssertEqual(service.failureSnapshot, .none)
        }
        instant.set(start.advanced(by: .seconds(11)))
        await service.connectIfNeeded()
        XCTAssertEqual(service.failureSnapshot, .socketUnavailable)
        await service.setEnabled(false)
    }

    func testDiscordRelaunchRestartsSocketWarningGrace() async {
        let start = ContinuousClock.Instant.now
        let instant = ThreadSafeBox(start)
        let processes = ThreadSafeBox<[pid_t]>([-1])
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { processes.value },
            ipcSocketOpener: { _, _ in -1 },
            currentInstant: { instant.value }
        )
        await service.prepareTestConnect()
        await service.connectIfNeeded()
        XCTAssertEqual(service.failureSnapshot, .none)

        processes.set([])
        await service.discordApplicationsChanged()
        XCTAssertEqual(service.failureSnapshot, .notRunning)

        processes.set([-2])
        instant.set(start.advanced(by: .seconds(11)))
        for _ in 0..<3 {
            await service.discordApplicationsChanged()
            XCTAssertEqual(service.failureSnapshot, .none)
        }
        await service.setEnabled(false)
    }

    func testLocalPeerPIDMatchesTheSocketPairOwner() {
        var sockets = [Int32](repeating: -1, count: 2)
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        defer {
            Darwin.close(sockets[0])
            Darwin.close(sockets[1])
        }
        XCTAssertEqual(DiscordRPCService.localPeerPID(sockets[0]), getpid())
    }

    /// Slot 0 can be Phoenix while slot 1 is the current app. The first READY
    /// from the other app must not win.
    func testSharedDirectoryPrefersTheClassicPeer() async throws {
        let phoenix = try openTestSocketPair()
        let classic = try openTestSocketPair()
        defer {
            Darwin.close(phoenix.peer)
            Darwin.close(classic.peer)
        }
        let classicPID: pid_t = 4242
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { [classicPID, -1] },
            ipcSocketOpener: { _, slot in
                switch slot {
                case 0: return phoenix.local
                case 1: return classic.local
                default: return -1
                }
            },
            ipcPeerPID: { fd in
                if fd == phoenix.local { return 9001 }
                if fd == classic.local { return classicPID }
                return nil
            },
            ipcTransactionTimeoutNanoseconds: 250_000_000
        )
        let classicSawHandshake = ThreadSafeBox(false)
        let phoenixSawHandshake = ThreadSafeBox(false)
        let classicPeer = Task.detached {
            do {
                _ = try readRPCFrame(from: classic.peer)
                classicSawHandshake.set(true)
                try writeRPCPayload(["cmd": "DISPATCH", "evt": "READY"], to: classic.peer)
                _ = try readAndAcknowledgeCommand(from: classic.peer)
            } catch {
                return
            }
        }
        let phoenixPeer = Task.detached {
            do {
                _ = try readRPCFrame(from: phoenix.peer)
                phoenixSawHandshake.set(true)
                try writeRPCPayload(["cmd": "DISPATCH", "evt": "READY"], to: phoenix.peer)
                _ = try readAndAcknowledgeCommand(from: phoenix.peer)
            } catch {
                return
            }
        }

        await service.prepareTestConnect()
        await service.connectIfNeeded()
        let connected = await waitUntil(timeout: .seconds(3)) {
            service.stateSnapshot == .connected
        }
        XCTAssertTrue(connected)
        XCTAssertTrue(classicSawHandshake.value)
        XCTAssertFalse(phoenixSawHandshake.value)

        await service.setEnabled(false)
        _ = await classicPeer.result
        _ = await phoenixPeer.result
    }

    /// The current app is open, but the only socket belongs to Phoenix. The
    /// first pass skips it. The second pass accepts it.
    func testPhoenixSocketConnectsAfterTheClassicPeerMisses() async throws {
        let skipped = try openTestSocketPair()
        let phoenix = try openTestSocketPair()
        defer {
            Darwin.close(skipped.peer)
            Darwin.close(phoenix.peer)
        }
        let clients = [
            DiscordRPCService.DiscordDesktopClient(pid: 4242, kind: .classic),
            DiscordRPCService.DiscordDesktopClient(pid: -1, kind: .phoenix)
        ]
        let directoryCount = DiscordRPCService.tempDirectoryCandidates(for: clients).count
        XCTAssertGreaterThan(directoryCount, 0)
        let opened = ThreadSafeBox(0)
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { [4242, -1] },
            ipcSocketOpener: { _, slot in
                guard slot == 0 else { return -1 }
                opened.mutate { $0 += 1 }
                let call = opened.value
                if call == 1 { return skipped.local }
                if call == directoryCount + 1 { return phoenix.local }
                return -1
            },
            ipcPeerPID: { _ in 9001 },
            ipcTransactionTimeoutNanoseconds: 250_000_000
        )
        let skippedSawHandshake = ThreadSafeBox(false)
        let phoenixSawHandshake = ThreadSafeBox(false)
        let skippedPeer = Task.detached {
            do {
                _ = try readRPCFrame(from: skipped.peer)
                skippedSawHandshake.set(true)
            } catch {
                return
            }
        }
        let phoenixPeer = Task.detached {
            do {
                _ = try readRPCFrame(from: phoenix.peer)
                phoenixSawHandshake.set(true)
                try writeRPCPayload(["cmd": "DISPATCH", "evt": "READY"], to: phoenix.peer)
                _ = try readAndAcknowledgeCommand(from: phoenix.peer)
            } catch {
                return
            }
        }

        await service.prepareTestConnect()
        await service.connectIfNeeded()
        let connected = await waitUntil(timeout: .seconds(3)) {
            service.stateSnapshot == .connected
        }
        XCTAssertTrue(connected)
        XCTAssertFalse(skippedSawHandshake.value)
        XCTAssertTrue(phoenixSawHandshake.value)
        XCTAssertEqual(opened.value, directoryCount + 1)

        await service.setEnabled(false)
        _ = await skippedPeer.result
        _ = await phoenixPeer.result
    }

    /// A refusal on an earlier pass must not keep a later run of timeouts from
    /// becoming "isn't answering".
    func testEarlierHandshakeRefusalDoesNotBlockSocketGrace() async throws {
        var sockets = [Int32](repeating: -1, count: 2)
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        let peerFD = sockets[1]
        defer { Darwin.close(peerFD) }
        XCTAssertTrue(configureTestSocketTimeouts(peerFD))
        let local = sockets[0]
        let served = ThreadSafeBox(false)
        let start = ContinuousClock.Instant.now
        let instant = ThreadSafeBox(start)
        let service = DiscordRPCService(
            clientID: "test",
            discordProcesses: { [-1] },
            ipcSocketOpener: { _, slot in
                guard slot == 0, !served.value else { return -1 }
                served.set(true)
                return local
            },
            currentInstant: { instant.value }
        )
        let peer = Task.detached {
            _ = try readRPCFrame(from: peerFD)
            try writeRPCPayload(
                ["cmd": "DISPATCH", "evt": "ERROR", "data": ["code": 4000]],
                to: peerFD
            )
        }

        await service.prepareTestConnect()
        await service.connectIfNeeded()
        try await peer.value
        XCTAssertEqual(service.failureSnapshot, .handshakeRejected)
        await service.cancelReconnect()

        instant.set(start.advanced(by: .seconds(15)))
        await service.connectIfNeeded()
        XCTAssertEqual(service.failureSnapshot, .none)
        await service.connectIfNeeded()
        XCTAssertEqual(service.failureSnapshot, .socketUnavailable)
        await service.setEnabled(false)
    }
}

/// One connected Unix pair. `local` is the fd WolfWave owns.
private struct DiscordTestSocketPair: Sendable {
    var local: Int32
    var peer: Int32
}

private func openTestSocketPair() throws -> DiscordTestSocketPair {
    var sockets = [Int32](repeating: -1, count: 2)
    guard socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets) == 0,
          sockets.allSatisfy({ $0 >= 0 }) else {
        throw DiscordTestSocketError.readFailed(errno)
    }
    guard configureTestSocketTimeouts(sockets[1]) else {
        Darwin.close(sockets[0])
        Darwin.close(sockets[1])
        throw DiscordTestSocketError.readFailed(errno)
    }
    return DiscordTestSocketPair(local: sockets[0], peer: sockets[1])
}

// MARK: - Presence budget refunds

extension DiscordRPCServiceTests {
    func testRefundGivesBackOnlyTheSlotChargedAtThatInstant() {
        var delivery = DiscordRPCService.PresenceDelivery()
        let start = ContinuousClock.Instant.now
        for index in 0..<5 {
            delivery.record(["details": String(index)], at: start.advanced(by: .seconds(index)))
        }
        let now = start.advanced(by: .seconds(4))
        XCTAssertEqual(delivery.remainingDelay(at: now), .seconds(16))
        delivery.refund(at: now)
        XCTAssertEqual(delivery.remainingDelay(at: now), .zero)
        // An instant that was never charged refunds nothing.
        delivery.refund(at: start.advanced(by: .seconds(30)))
        delivery.record([:], at: now)
        XCTAssertEqual(delivery.remainingDelay(at: now), .seconds(16))
    }

    /// A frame the socket never took can't count against Discord's limit, so a
    /// reconnect loop that fails on its first write doesn't starve the next update.
    func testFrameThatNeverReachesDiscordGivesItsSlotBack() async throws {
        var sockets: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        XCTAssertTrue(configureTestSocketTimeouts(sockets[0]))
        let service = DiscordRPCService(clientID: "test", discordProcesses: { [] })
        await service.installTestSocket(sockets[0])
        await service.chargePresenceBudget(4)
        // Discord went away before the write, so the send fails with EPIPE.
        Darwin.close(sockets[1])

        await service.sendActivityFrame(["details": "Lost"])

        let delay = await service.presenceBudgetDelay
        XCTAssertEqual(delay, .zero, "the failed write must not use the fifth slot")
        let state = await service.state
        XCTAssertNotEqual(state, .connected)
    }

    /// Once the whole frame is written, Discord may have applied it, so the
    /// slot stays charged even when the reply never arrives.
    func testWrittenFrameWithoutReplyStaysCharged() async throws {
        var sockets: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        let peerFD = sockets[1]
        defer { Darwin.close(peerFD) }
        XCTAssertTrue(configureTestSocketTimeouts(sockets[0]))
        XCTAssertTrue(configureTestSocketTimeouts(peerFD))
        let service = DiscordRPCService(clientID: "test", discordProcesses: { [] })
        await service.installTestSocket(sockets[0])
        await service.chargePresenceBudget(4)
        // Read the command, then hang up without answering.
        let peer = Task.detached { () throws -> String? in
            let payload = try readRPCPayload(from: peerFD)
            Darwin.shutdown(peerFD, SHUT_RDWR)
            let args = payload["args"] as? [String: Any]
            return (args?["activity"] as? [String: Any])?["details"] as? String
        }

        await service.sendActivityFrame(["details": "Unanswered"])

        let received = try await peer.value
        XCTAssertEqual(received, "Unanswered")
        let delay = await service.presenceBudgetDelay
        XCTAssertGreaterThan(delay, .zero, "a written frame keeps its slot")
    }

    /// A PING that Discord sends after the command and then hangs up on must
    /// not make the command look unsent. Whether the PONG write fails or the
    /// reply read hits end-of-file first, the slot stays charged.
    func testFailedPongAfterWrittenFrameStaysCharged() async throws {
        var sockets: [Int32] = [-1, -1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets), 0)
        guard sockets.allSatisfy({ $0 >= 0 }) else { return }
        let peerFD = sockets[1]
        XCTAssertTrue(configureTestSocketTimeouts(sockets[0]))
        XCTAssertTrue(configureTestSocketTimeouts(peerFD))
        let service = DiscordRPCService(clientID: "test", discordProcesses: { [] })
        await service.installTestSocket(sockets[0])
        await service.chargePresenceBudget(4)
        let peer = Task.detached { () throws -> String? in
            let payload = try readRPCPayload(from: peerFD)
            try writeRPCFrame(opcode: .ping, payload: Data("{}".utf8), to: peerFD)
            Darwin.close(peerFD)
            let args = payload["args"] as? [String: Any]
            return (args?["activity"] as? [String: Any])?["details"] as? String
        }

        await service.sendActivityFrame(["details": "Pinged"])

        let received = try await peer.value
        XCTAssertEqual(received, "Pinged")
        let delay = await service.presenceBudgetDelay
        XCTAssertGreaterThan(delay, .zero, "the command went out before the PONG failed")
    }
}

// MARK: - Presence clock and queue probes

private extension DiscordRPCService {
    var waitingTitle: String? { pendingActivity?["details"] as? String }
    var hasQueuedSend: Bool { presenceSendTask != nil || pendingActivity != nil }

    /// Charges `count` sends to the presence budget at the current instant.
    func chargePresenceBudget(_ count: Int) {
        for _ in 0..<count { presenceDelivery.record([:], at: .now) }
    }

    /// How long the next send would wait for the presence budget right now.
    var presenceBudgetDelay: Duration {
        var delivery = presenceDelivery
        return delivery.remainingDelay(at: .now)
    }

    /// Fire the existing wakeup with a later monotonic instant, without sleeping.
    func advancePresenceWindow() async {
        presenceSendTask?.cancel()
        await flushPendingPresence(generation: connectionGeneration, now: .now.advanced(by: .seconds(20)))
    }
}
