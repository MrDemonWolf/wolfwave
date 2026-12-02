//
//  PaidRequestSettlementTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-11-23.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Testing
import Foundation
@testable import WolfWave

/// Channel points are spent only when the song plays. The queue reports each
/// paid request once (played, or left without playing), and the Twitch service
/// keeps the redemption open until then, fulfilling or refunding it. Replay,
/// duplicate delivery, and teardown must not refund a song that's still waiting.
@Suite("Paid request settlement", .serialized, .isolatedSharedTestState)
@MainActor
struct PaidRequestSettlementTests {

    // MARK: - Helpers

    /// Stores reward `reward` owned by broadcaster `broadcaster`.
    private func installManagedRewardIdentity() {
        clearManagedRewardIdentity()
        #expect(TwitchManagedRewardStore.store(
            .init(rewardID: "reward", broadcasterID: "broadcaster"), replacing: .none))
    }

    /// Removes the stored reward id and its owner identity.
    private func clearManagedRewardIdentity() {
        DefaultsStore.store.removeObject(forKey: AppConstants.UserDefaults.songRequestChannelPointsRewardID)
        DefaultsStore.store.removeObject(forKey: AppConstants.UserDefaults.songRequestChannelPointsRewardIdentity)
    }

    /// A channel-point request item.
    private func paidItem(_ title: String, user: String = "viewer") -> SongRequestItem {
        SongRequestItem(
            song: makeTestSong(id: testSongID(for: title), title: title),
            requesterUsername: user,
            channelPointRedemption: .init(redemptionID: "r-\(title)", rewardID: "reward"))
    }

    /// A FIFO queue recording every settlement report as (redemptionID, played).
    private func recordingQueue() -> (SongRequestQueue, ThreadSafeBox<[String]>) {
        DefaultsStore.store.set(false, forKey: AppConstants.UserDefaults.songRequestFairShare)
        let queue = SongRequestQueue()
        let reports = ThreadSafeBox<[String]>([])
        queue.onPaidRequestSettled = { redemption, played in
            reports.mutate { $0.append("\(redemption.redemptionID):\(played ? "played" : "refund")") }
        }
        return (queue, reports)
    }

    // MARK: - Queue reports

    @Test("a paid song that starts playing is reported as played, once")
    func commitReportsPlayed() throws {
        let (queue, reports) = recordingQueue()
        _ = queue.add(paidItem("A"))
        let head = try #require(queue.peekNext())

        queue.commitNext(id: head.id)
        queue.clearNowPlaying()

        #expect(reports.value == ["r-A:played"])
    }

    @Test("every way a paid song leaves without playing reports a refund")
    func removalsReportRefund() throws {
        let (queue, reports) = recordingQueue()
        // One viewer each, so the per-viewer limit doesn't turn any away.
        for title in ["A", "B", "C", "D", "E"] { _ = queue.add(paidItem(title, user: "viewer-\(title)")) }
        queue.addPending(paidItem("P"))
        queue.addPending(paidItem("Q"))

        let head = try #require(queue.peekNext())
        queue.removeNext(id: head.id)                       // unplayable: A
        queue.remove(atPosition: 1)                         // mod #1: B
        let third = try #require(queue.items.first)
        queue.remove(id: third.id)                          // settings remove: C
        let pending = try #require(queue.pending.first)
        queue.declinePending(id: pending.id)                // decline: P
        queue.clear()                                       // clear: D, E, Q

        #expect(reports.value == [
            "r-A:refund", "r-B:refund", "r-C:refund", "r-P:refund",
            "r-D:refund", "r-E:refund", "r-Q:refund"
        ])
    }

    @Test("approving a paid request doesn't settle it; it still waits to play")
    func approvalDoesNotSettle() throws {
        let (queue, reports) = recordingQueue()
        queue.addPending(paidItem("A"))
        let pending = try #require(queue.pending.first)

        let item = try #require(queue.takePending(id: pending.id))
        queue.addApproved(item)

        #expect(reports.value.isEmpty)
    }

    @Test("chat requests are never reported")
    func chatRequestsNotReported() {
        let (queue, reports) = recordingQueue()
        _ = queue.add(makeTestRequestItem(title: "Chat", artist: "Artist", requesterUsername: "viewer"))
        queue.clear()
        #expect(reports.value.isEmpty)
    }

    // MARK: - Which results wait

    @Test("queued and pending songs keep their redemption open; playing now and refusals don't")
    func waitsForPlayback() {
        let item = paidItem("A")
        #expect(TwitchChatService.waitsForPlayback(.added(item: item, position: 2, wait: .minutes(4))))
        #expect(TwitchChatService.waitsForPlayback(.added(item: item, position: 1, wait: .onHold)))
        #expect(TwitchChatService.waitsForPlayback(.pendingApproval(item: item)))
        #expect(!TwitchChatService.waitsForPlayback(.added(item: item, position: 1, wait: .playingNow)))
        #expect(!TwitchChatService.waitsForPlayback(.queueFull(max: 10)))
        #expect(!TwitchChatService.waitsForPlayback(.explicitBlocked))
    }

    // MARK: - Twitch service

    /// What ``makeTwitch(prefix:)`` hands back.
    private struct Harness {
        let service: TwitchChatService
        let outbox: TwitchRedemptionResolutionOutbox
        let patches: ThreadSafeBox<[String]>
        let directory: URL
    }

    /// A chat service over a fresh outbox with no remote redemptions and
    /// successful PATCH calls. Credentials match the "broadcaster" account.
    private func makeTwitch(prefix: String) async throws -> Harness {
        try KeychainService.saveTwitchCredentialGrant(.init(accessToken: "token", userID: "broadcaster"))
        let directory = makeIsolatedTempDirectory(prefix: prefix)
        let outbox = TwitchRedemptionResolutionOutbox(fileURL: directory.appending(path: "outbox.json"))
        let patches = ThreadSafeBox<[String]>([])
        let handler: MockURLProtocol.Handler = { request in
            if request.httpMethod == "GET" {
                return (
                    MockURLProtocol.httpResponse(for: request, status: 200),
                    Data(#"{"data":[],"pagination":{}}"#.utf8))
            }
            if request.httpMethod == "PATCH" { patches.mutate { $0.append(requestBodyString(request)) } }
            return (MockURLProtocol.httpResponse(for: request, status: 204), Data())
        }
        let service = TwitchChatService(
            channelPointsService: TwitchChannelPointsService(session: MockURLProtocol.makeSession(handler: handler)),
            redemptionResolutionOutbox: outbox)
        await service.configureBroadcasterRedemptionCredentialsForTesting(broadcasterID: "broadcaster")
        return Harness(service: service, outbox: outbox, patches: patches, directory: directory)
    }

    @Test("a waiting song's redemption survives replay and is fulfilled when it plays")
    func replaySkipsWaitingThenFulfils() async throws {
        installManagedRewardIdentity()
        defer { clearManagedRewardIdentity() }
        let harness = try await makeTwitch(prefix: "paid-replay")
        let (service, outbox, patches) = (harness.service, harness.outbox, harness.patches)
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        let intake = try outbox.enqueueIntake(
            broadcasterID: "broadcaster", rewardID: "reward", redemptionID: "waiting").item

        await service.holdRedemptionUntilPlayback(intake)
        await service.replayPendingRedemptionResolutions()

        #expect(outbox.pendingItems().first?.isIntake == true)
        #expect(patches.value.isEmpty)

        await service.settleQueuedRedemption(redemptionID: "waiting", rewardID: "reward", played: true)
        #expect(await waitUntil { outbox.pendingItems().isEmpty })
        #expect(patches.value.contains { $0.contains(#""status":"FULFILLED""#) })
        #expect(!patches.value.contains { $0.contains(#""status":"CANCELED""#) })
    }

    @Test("a waiting song removed before it plays is refunded, and a late report can't flip it")
    func removalRefundsOnce() async throws {
        installManagedRewardIdentity()
        defer { clearManagedRewardIdentity() }
        let harness = try await makeTwitch(prefix: "paid-refund")
        let (service, outbox, patches) = (harness.service, harness.outbox, harness.patches)
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        let intake = try outbox.enqueueIntake(
            broadcasterID: "broadcaster", rewardID: "reward", redemptionID: "removed").item
        await service.holdRedemptionUntilPlayback(intake)

        await service.settleQueuedRedemption(redemptionID: "removed", rewardID: "reward", played: false)
        await service.settleQueuedRedemption(redemptionID: "removed", rewardID: "reward", played: true)

        #expect(await waitUntil { outbox.pendingItems().isEmpty })
        #expect(patches.value.filter { $0.contains(#""status":"CANCELED""#) }.count == 1)
        #expect(!patches.value.contains { $0.contains(#""status":"FULFILLED""#) })
    }

    @Test("leftover intake with no waiting song is refunded on replay (quit or crash)")
    func unownedIntakeStillRefunds() async throws {
        installManagedRewardIdentity()
        defer { clearManagedRewardIdentity() }
        let harness = try await makeTwitch(prefix: "paid-orphan")
        let (service, outbox, patches) = (harness.service, harness.outbox, harness.patches)
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        _ = try outbox.enqueueIntake(broadcasterID: "broadcaster", rewardID: "reward", redemptionID: "orphan")

        await service.replayPendingRedemptionResolutions()

        #expect(await waitUntil { outbox.pendingItems().isEmpty })
        #expect(patches.value.contains { $0.contains(#""status":"CANCELED""#) })
    }

    @Test("a duplicate delivery for a waiting song doesn't refund it")
    func duplicateDeliveryKeepsWaitingSong() async throws {
        installManagedRewardIdentity()
        defer { clearManagedRewardIdentity() }
        let harness = try await makeTwitch(prefix: "paid-duplicate")
        let (service, outbox, patches) = (harness.service, harness.outbox, harness.patches)
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        let intake = try outbox.enqueueIntake(
            broadcasterID: "broadcaster", rewardID: "reward", redemptionID: "dup").item
        await service.holdRedemptionUntilPlayback(intake)

        await service.handleChannelPointsRedemption(TwitchChatServiceTests.redemptionPayload(id: "dup"))

        #expect(outbox.pendingItems().first?.isIntake == true)
        #expect(patches.value.isEmpty)
    }

    @Test("confirmed sign-out refunds a held reward and preserves chat requests")
    func signOutRemovesOnlyPaidRequests() async throws {
        installManagedRewardIdentity()
        defer { clearManagedRewardIdentity() }
        let harness = try await makeTwitch(prefix: "paid-sign-out")
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        let queue = SongRequestQueue()
        let songs = SongRequestService(queue: queue, musicController: MockAppleMusicController())
        await harness.service.setSongRequestServiceReference(songs)
        queue.addPending(paidItem("A"))
        let chat = makeTestRequestItem(title: "Chat", artist: "Artist", requesterUsername: "other")
        _ = queue.add(chat)
        let intake = try harness.outbox.enqueueIntake(
            broadcasterID: "broadcaster", rewardID: "reward", redemptionID: "r-A").item
        await harness.service.holdRedemptionUntilPlayback(intake)

        #expect(await harness.service.leaveChannel(refundWaitingRequests: true))
        // A repeated or retried sign-out must not refund the same redemption again.
        await harness.service.leaveChannel(refundWaitingRequests: true)

        #expect(queue.pending.isEmpty)
        #expect(queue.items.map(\.id) == [chat.id])
        #expect(harness.patches.value.filter { $0.contains(#""status":"CANCELED""#) }.count == 1)
        #expect(await harness.service.signOutRefundedRequestCount == 1)
    }

    @Test("credential teardown preserves intake while a song still waits")
    func teardownPreservesWaitingSong() async throws {
        installManagedRewardIdentity()
        defer { clearManagedRewardIdentity() }
        let harness = try await makeTwitch(prefix: "paid-teardown")
        let (service, outbox, patches) = (harness.service, harness.outbox, harness.patches)
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        let intake = try outbox.enqueueIntake(
            broadcasterID: "broadcaster", rewardID: "reward", redemptionID: "teardown").item
        await service.holdRedemptionUntilPlayback(intake)

        #expect(!(await service.leaveChannel()))
        #expect(outbox.pendingItems().first?.isIntake == true)
        #expect(patches.value.isEmpty)
        #expect(await service.intakeAwaitsPlayback(intake.id))
    }

    // MARK: - Aborted credential teardown

    /// What ``makeLiveTwitch(prefix:refundGate:)`` hands back.
    private struct LiveHarness {
        let service: TwitchChatService
        let outbox: TwitchRedemptionResolutionOutbox
        /// Twitch calls in order: `pause`, `unpause`, `refund`, `refund-failed`,
        /// `fetch-unfulfilled`, `reward-exists`, `subscribe`.
        let operations: ThreadSafeBox<[String]>
        let directory: URL
    }

    /// Helix fakes for a live broadcaster session. Lists no unfulfilled
    /// redemptions, reports the stored reward as present, and accepts every
    /// PATCH except the first refund. That one fails with 410, a status the
    /// resolution worker gives up on, so the refund stays in the outbox and the
    /// teardown's drain fails. With `refundGate`, the first refund signals
    /// `entered` and waits (up to 2 s) for `release` before failing.
    private nonisolated static func liveChannelPointsHandler(
        operations: ThreadSafeBox<[String]>,
        refundGate: (entered: DispatchSemaphore, release: DispatchSemaphore)?
    ) -> MockURLProtocol.Handler {
        { request in
            if request.httpMethod == "GET" {
                let listsRedemptions = request.url?.path.hasSuffix("/redemptions") == true
                operations.mutate { $0.append(listsRedemptions ? "fetch-unfulfilled" : "reward-exists") }
                let json = listsRedemptions ? #"{"data":[],"pagination":{}}"# : #"{"data":[{"id":"reward"}]}"#
                return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
            }
            let body = requestBodyString(request)
            if body.contains(#""status":"CANCELED""#) {
                var isFirstRefund = false
                operations.mutate {
                    isFirstRefund = !$0.contains("refund-failed")
                    $0.append(isFirstRefund ? "refund-failed" : "refund")
                }
                guard isFirstRefund else { return (MockURLProtocol.httpResponse(for: request, status: 204), Data()) }
                if let refundGate {
                    refundGate.entered.signal()
                    _ = refundGate.release.wait(timeout: .now() + 2)
                }
                return (MockURLProtocol.httpResponse(for: request, status: 410), Data())
            }
            if body.contains(#""is_paused":true"#) {
                operations.mutate { $0.append("pause") }
            } else if body.contains(#""is_paused":false"#) {
                operations.mutate { $0.append("unpause") }
            }
            return (MockURLProtocol.httpResponse(for: request, status: 204), Data())
        }
    }

    /// A chat service connected to a fake EventSub socket as the "broadcaster"
    /// account (broadcaster doubles as bot), with Helix answered by
    /// ``liveChannelPointsHandler(operations:refundGate:)``. EventSub
    /// subscriptions succeed; any other network call (a reconnect) gets 503.
    private func makeLiveTwitch(
        prefix: String,
        refundGate: (entered: DispatchSemaphore, release: DispatchSemaphore)? = nil
    ) async throws -> (harness: LiveHarness, source: URLSessionWebSocketTask) {
        try KeychainService.saveTwitchCredentialGrant(.init(accessToken: "token", userID: "broadcaster"))
        let directory = makeIsolatedTempDirectory(prefix: prefix)
        let outbox = TwitchRedemptionResolutionOutbox(fileURL: directory.appending(path: "outbox.json"))
        let operations = ThreadSafeBox<[String]>([])
        let eventSub = MockURLProtocol.makeSession(handler: { request in
            operations.mutate { $0.append("subscribe") }
            return (
                MockURLProtocol.httpResponse(for: request, status: 202),
                Data(#"{"data":[{"id":"subscription"}]}"#.utf8))
        })
        let offline = MockURLProtocol.makeSession(handler: { request in
            (MockURLProtocol.httpResponse(for: request, status: 503), Data())
        })
        let helix = MockURLProtocol.makeSession(
            handler: Self.liveChannelPointsHandler(operations: operations, refundGate: refundGate))
        let service = TwitchChatService(
            eventSubHTTPClient: HTTPClient(session: eventSub),
            helixHTTPClient: HTTPClient(session: offline),
            channelPointsService: TwitchChannelPointsService(session: helix),
            redemptionResolutionOutbox: outbox,
            redemptionClientIDProvider: { "client" },
            eventSubWebSocketFactory: { URLSession(configuration: .ephemeral).webSocketTask(with: $0) },
            eventSubWebSocketResume: { _ in })
        let url = try #require(URL(string: "wss://eventsub.example.invalid/ws"))
        let source = URLSession(configuration: .ephemeral).webSocketTask(with: url)
        _ = await service.installLiveChatSessionForTesting(source, botID: "broadcaster")
        let harness = LiveHarness(service: service, outbox: outbox, operations: operations, directory: directory)
        return (harness, source)
    }

    /// Turns on Song Requests with channel points (Bits off), so a reconcile
    /// can make the managed reward redeemable again.
    private func enableChannelPointRequests() {
        DefaultsStore.store.set(true, forKey: AppConstants.UserDefaults.songRequestEnabled)
        DefaultsStore.store.set(true, forKey: AppConstants.UserDefaults.songRequestChannelPointsEnabled)
        DefaultsStore.store.set(false, forKey: AppConstants.UserDefaults.songRequestBitsEnabled)
    }

    /// Removes the keys ``enableChannelPointRequests()`` set.
    private func clearChannelPointRequests() {
        DefaultsStore.store.removeObject(forKey: AppConstants.UserDefaults.songRequestEnabled)
        DefaultsStore.store.removeObject(forKey: AppConstants.UserDefaults.songRequestChannelPointsEnabled)
        DefaultsStore.store.removeObject(forKey: AppConstants.UserDefaults.songRequestBitsEnabled)
    }

    /// Queues paid song "A" as a waiting song that owns intake `r-A`.
    @discardableResult
    private func queueWaitingPaidSong(
        on service: TwitchChatService,
        outbox: TwitchRedemptionResolutionOutbox
    ) async throws -> SongRequestQueue {
        let queue = SongRequestQueue()
        let songs = SongRequestService(queue: queue, musicController: MockAppleMusicController())
        await service.setSongRequestServiceReference(songs)
        queue.addPending(paidItem("A"))
        let intake = try outbox.enqueueIntake(
            broadcasterID: "broadcaster", rewardID: "reward", redemptionID: "r-A").item
        await service.holdRedemptionUntilPlayback(intake)
        return queue
    }

    @Test("a sign-out that fails after pausing the reward reopens it and keeps chat connected")
    func abortedTeardownReopensReward() async throws {
        installManagedRewardIdentity()
        enableChannelPointRequests()
        defer {
            clearManagedRewardIdentity()
            clearChannelPointRequests()
        }
        let (harness, _) = try await makeLiveTwitch(prefix: "paid-abort-reopen")
        let (service, outbox, operations) = (harness.service, harness.outbox, harness.operations)
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        let queue = try await queueWaitingPaidSong(on: service, outbox: outbox)

        // The reward is paused, then the refund fails, so the drain can't finish.
        #expect(!(await service.leaveChannel(refundWaitingRequests: true)))
        #expect(queue.pending.isEmpty)
        #expect(operations.value.prefix(3) == ["pause", "fetch-unfulfilled", "refund-failed"])

        // The reconcile replays the kept refund, then makes the reward redeemable.
        #expect(await waitUntil { operations.value.contains("unpause") })
        let completed = operations.value
        #expect(completed.filter { $0 == "refund" }.count == 1)
        let refundIndex = try #require(completed.firstIndex(of: "refund"))
        let unpauseIndex = try #require(completed.firstIndex(of: "unpause"))
        #expect(refundIndex < unpauseIndex)
        #expect(outbox.pendingItems().isEmpty)
        // Chat never dropped: the socket and the signed-in identity are kept.
        #expect(await service.hasEventSubTransportForTesting)
        #expect(!(await service.hasScheduledReconnectForTesting))
        #expect(await service.managedRedemptionIdentityForTesting().broadcasterID == "broadcaster")
    }

    @Test("a stale aborted sign-out leaves the reward paused when a newer session took over")
    func supersededAbortedTeardownKeepsRewardPaused() async throws {
        installManagedRewardIdentity()
        enableChannelPointRequests()
        defer {
            clearManagedRewardIdentity()
            clearChannelPointRequests()
        }
        let gate = (entered: DispatchSemaphore(value: 0), release: DispatchSemaphore(value: 0))
        let (harness, _) = try await makeLiveTwitch(prefix: "paid-abort-stale", refundGate: gate)
        let (service, outbox, operations) = (harness.service, harness.outbox, harness.operations)
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        try await queueWaitingPaidSong(on: service, outbox: outbox)

        let leaving = Task { await service.leaveChannel(refundWaitingRequests: true) }
        #expect(await waitForSemaphore(gate.entered, timeout: .now() + 2))
        await service.supersedeChannelOwnershipForTesting()
        gate.release.signal()
        #expect(!(await leaving.value))

        // The reopen runs on the actor after teardown returns; give it time to
        // (wrongly) start before checking that nothing was sent.
        try await Task.sleep(for: .milliseconds(300))
        #expect(!operations.value.contains("unpause"))
        #expect(!operations.value.contains("subscribe"))
        #expect(outbox.pendingItems().map(\.isIntake) == [false])
        #expect(!(await service.hasScheduledReconnectForTesting))
    }

    @Test("a sign-out that fails after closing the socket keeps the refund and reconnects chat")
    func abortedTeardownAfterSocketCloseReconnects() async throws {
        installManagedRewardIdentity()
        defer { clearManagedRewardIdentity() }
        let (harness, source) = try await makeLiveTwitch(prefix: "paid-abort-reconnect")
        let (service, outbox, operations) = (harness.service, harness.outbox, harness.operations)
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        // A paid frame already queued when the socket closes lands as intake.
        await service.installReceiveLoopEndingOnSocketCloseForTesting(
            source, then: .deliverPaidIntake(redemptionID: "late"))

        #expect(!(await service.leaveChannel()))

        let scheduled = await service.hasScheduledReconnectForTesting
        let hasTransport = await service.hasEventSubTransportForTesting
        let identity = await service.managedRedemptionIdentityForTesting()
        await service.cancelRefreshReconnectForTesting()
        #expect(scheduled)
        #expect(!hasTransport)
        #expect(identity.broadcasterID == "broadcaster")
        #expect(operations.value == ["pause", "fetch-unfulfilled", "refund-failed"])
        let kept = outbox.pendingItems()
        #expect(kept.map(\.redemptionID) == ["late"])
        #expect(kept.map(\.isIntake) == [false])
    }

    @Test("a stale sign-out abort doesn't reconnect when a newer session took over")
    func supersededAbortAfterSocketCloseDoesNotReconnect() async throws {
        installManagedRewardIdentity()
        defer { clearManagedRewardIdentity() }
        let (harness, source) = try await makeLiveTwitch(prefix: "paid-abort-no-reconnect")
        let (service, operations) = (harness.service, harness.operations)
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        await service.installReceiveLoopEndingOnSocketCloseForTesting(source, then: .supersedeOwnership)

        #expect(!(await service.leaveChannel()))

        let scheduled = await service.hasScheduledReconnectForTesting
        await service.cancelRefreshReconnectForTesting()
        #expect(!scheduled)
        #expect(operations.value == ["pause", "fetch-unfulfilled"])
        #expect(harness.outbox.pendingItems().isEmpty)
    }
}

// MARK: - Sign-out banner

/// Kept outside the struct body so the suite stays under SwiftLint's type-body limit.
extension PaidRequestSettlementTests {

    @Test("a sign-out that fails after its refund step says the requests are being refunded")
    func failedSignOutAfterRefundSaysSo() async throws {
        installManagedRewardIdentity()
        defer { clearManagedRewardIdentity() }
        let harness = try await makeTwitch(prefix: "paid-sign-out-failed")
        defer { try? FileManager.default.removeItem(at: harness.directory) }
        let queue = SongRequestQueue()
        let songs = SongRequestService(queue: queue, musicController: MockAppleMusicController())
        await harness.service.setSongRequestServiceReference(songs)
        queue.addPending(paidItem("A"))
        let intake = try harness.outbox.enqueueIntake(
            broadcasterID: "broadcaster", rewardID: "reward", redemptionID: "r-A").item
        await harness.service.holdRedemptionUntilPlayback(intake)
        // The refund step runs, then disconnecting from Twitch fails.
        let viewModel = TwitchViewModel(
            cancelTokenValidationSchedule: {},
            restartTokenValidationSchedule: {},
            leaveAccountService: { leaving, _, refund in
                if refund { await leaving?.refundWaitingRequestsForSignOut() }
                return false
            })
        viewModel.twitchService = harness.service

        let signedOut = await viewModel.clearCredentials(refundWaitingRequests: true)

        #expect(!signedOut)
        #expect(queue.pending.isEmpty)
        #expect(viewModel.connectionError?.id == "twitch.signOutDisconnectFailed")
        #expect(viewModel.connectionError?.message.contains("already removed") == true)
        #expect(await waitUntil { harness.outbox.pendingItems().isEmpty })
        #expect(harness.patches.value.contains { $0.contains(#""status":"CANCELED""#) })
    }
}

/// What a fake EventSub receive loop does once teardown closes its socket.
private enum ReceiveLoopCloseAction {
    /// A paid redemption frame was already queued: its intake lands in the outbox.
    case deliverPaidIntake(redemptionID: String)
    /// A newer join or leave takes channel ownership before the loop exits.
    case supersedeOwnership
}

/// Test seams for teardown aborts that happen after the EventSub socket closes.
private extension TwitchChatService {
    /// Installs a receive loop that ends only after teardown's intake quiesce
    /// cancels `source`, running `action` on the actor just before it ends,
    /// the way a real loop routes its last frame and exits.
    func installReceiveLoopEndingOnSocketCloseForTesting(
        _ source: URLSessionWebSocketTask,
        then action: ReceiveLoopCloseAction
    ) {
        receiveTask = Task { [weak self] in
            // Bounded (5 s) so a regression fails the test instead of hanging it.
            for _ in 0..<500 {
                if await self?.endReceiveLoopIfSocketClosedForTesting(source, then: action) != false { return }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    /// Once `source` has left the suspended state (teardown cancelled it),
    /// runs `action` and clears `receiveTask`.
    ///
    /// - Returns: Whether the loop ended.
    func endReceiveLoopIfSocketClosedForTesting(
        _ source: URLSessionWebSocketTask,
        then action: ReceiveLoopCloseAction
    ) -> Bool {
        guard source.state != .suspended else { return false }
        switch action {
        case let .deliverPaidIntake(redemptionID):
            _ = try? redemptionResolutionOutbox.enqueueIntake(
                broadcasterID: "broadcaster", rewardID: "reward", redemptionID: redemptionID)
        case .supersedeOwnership:
            supersedeChannelOwnershipForTesting()
        }
        receiveTask = nil
        return true
    }
}
