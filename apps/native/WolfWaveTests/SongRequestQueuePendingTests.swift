//
//  SongRequestQueuePendingTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-07-14.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import XCTest

@testable import WolfWave

/// Approval holding-pen behavior on `SongRequestQueue` (the WW-27 opt-in
/// screening mode). Pure queue logic, no music/network dependencies.
@MainActor
final class SongRequestQueuePendingTests: WolfWaveTestCase {
    var queue: SongRequestQueue!

    override func setUp() async throws {
        try await super.setUp()
        queue = SongRequestQueue()
        resetAllSettings()
    }

    override func tearDown() async throws {
        queue = nil
        resetAllSettings()
        try await super.tearDown()
    }

    func testAddPendingHoldsWithoutTouchingQueue() {
        let item = makeTestRequestItem(title: "Howl", artist: "Grey Wolf", requesterUsername: "viewer1")
        let result = queue.addPending(item)
        guard case .added = result else { return XCTFail("expected .added, got \(result)") }
        XCTAssertEqual(queue.pendingCount, 1)
        XCTAssertTrue(queue.isEmpty, "pending must not reach the live queue")
    }

    func testAddPendingDedupsSameSongSameUser() {
        let a = makeTestRequestItem(title: "Howl", artist: "Grey Wolf", requesterUsername: "viewer1")
        let b = makeTestRequestItem(title: "howl", artist: "grey wolf", requesterUsername: "VIEWER1")
        _ = queue.addPending(a)
        guard case .alreadyInQueue = queue.addPending(b) else {
            return XCTFail("expected duplicate rejection")
        }
        XCTAssertEqual(queue.pendingCount, 1)
    }

    func testApproveFlowMovesPendingToQueueBypassingPerUserLimit() {
        // Per-user limit of 1: two pending items from the same user must both be
        // approvable, since the manual approval is the gate (addApproved skips the
        // per-user check).
        DefaultsStore.store.set(1, forKey: AppConstants.UserDefaults.songRequestPerUserLimit)
        let a = makeTestRequestItem(title: "Song A", artist: "Wolf", requesterUsername: "viewer1")
        let b = makeTestRequestItem(title: "Song B", artist: "Wolf", requesterUsername: "viewer1")
        _ = queue.addPending(a)
        _ = queue.addPending(b)

        let takenA = queue.takePending(id: a.id)
        XCTAssertEqual(takenA?.id, a.id)
        guard case .added = queue.addApproved(a) else { return XCTFail("approve A failed") }
        guard case .added = queue.addApproved(b) else {
            return XCTFail("approve B failed: per-user limit should not apply to approvals")
        }
        XCTAssertEqual(queue.count, 2)
        XCTAssertEqual(queue.pendingCount, 1, "only A was taken; B is still pending")
    }

    func testAddPendingDedupesAgainstLiveQueueAndNowPlaying() {
        let queued = makeTestRequestItem(title: "Live", artist: "Wolf", requesterUsername: "viewer1")
        _ = queue.add(queued)
        // Same song + user already in the live queue: must not park in pending.
        let dupOfQueued = makeTestRequestItem(title: "live", artist: "wolf", requesterUsername: "VIEWER1")
        guard case .alreadyInQueue = queue.addPending(dupOfQueued) else {
            return XCTFail("expected dedupe against the live queue")
        }
        XCTAssertEqual(queue.pendingCount, 0)

        // Same song + user now-playing: also rejected.
        _ = queue.dequeue() // moves `queued` to nowPlaying
        let dupOfNowPlaying = makeTestRequestItem(title: "Live", artist: "Wolf", requesterUsername: "viewer1")
        guard case .alreadyInQueue = queue.addPending(dupOfNowPlaying) else {
            return XCTFail("expected dedupe against now-playing")
        }
        XCTAssertEqual(queue.pendingCount, 0)
    }

    func testLiveAddRejectsDuplicateOfRequestStillAwaitingApproval() {
        let held = makeTestRequestItem(title: "Howl", artist: "Wolf", requesterUsername: "viewer")
        let duplicate = makeTestRequestItem(title: "howl", artist: "wolf", requesterUsername: "VIEWER")
        _ = queue.addPending(held)

        guard case .alreadyInQueue = queue.add(duplicate) else {
            return XCTFail("Turning off approval must not let a held request queue twice")
        }
        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual(queue.approvePending(id: held.id)?.item.id, held.id)
        XCTAssertEqual(queue.items, [held])
    }

    func testFullQueuePreservesPendingOrderAfterLimitIsLowered() async {
        DefaultsStore.store.set(2, forKey: AppConstants.UserDefaults.songRequestMaxQueueSize)
        let service = SongRequestService(
            queue: queue,
            musicController: MockAppleMusicController()
        )
        _ = queue.add(makeTestRequestItem(title: "Occupant", artist: "Wolf", requesterUsername: "v1"))
        let held = makeTestRequestItem(title: "Waiting", artist: "Wolf", requesterUsername: "v2")
        _ = queue.addPending(held)

        let next = makeTestRequestItem(title: "Next", artist: "Wolf", requesterUsername: "v3")
        _ = queue.addPending(next)
        DefaultsStore.store.set(1, forKey: AppConstants.UserDefaults.songRequestMaxQueueSize)

        let approved = await service.approve(id: held.id)
        XCTAssertNil(approved, "approve must fail when the queue is full")
        XCTAssertEqual(queue.count, 1, "live queue unchanged")
        XCTAssertEqual(queue.pending.map(\.id), [held.id, next.id])
    }

    func testTakePendingUnknownIDReturnsNil() {
        XCTAssertNil(queue.takePending(id: UUID()))
    }

    func testClearAlsoDropsPending() {
        _ = queue.addPending(makeTestRequestItem(title: "P", artist: "W", requesterUsername: "v"))
        _ = queue.add(makeTestRequestItem(title: "Q", artist: "W", requesterUsername: "v2"))
        _ = queue.clear()
        XCTAssertEqual(queue.pendingCount, 0)
        XCTAssertTrue(queue.isEmpty)
    }
}
