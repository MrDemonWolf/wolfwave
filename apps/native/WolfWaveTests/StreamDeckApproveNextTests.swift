//
//  StreamDeckApproveNextTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-10-15.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import XCTest
@testable import WolfWave

/// The Stream Deck "Approve Next" key must report what actually happened. When
/// the live queue is full, `approve(id:)` leaves the request in pending, so
/// the key has to fail instead of flashing success.
@MainActor
final class StreamDeckApproveNextTests: WolfWaveTestCase {

    override func tearDown() async throws {
        DefaultsStore.store.removeObject(forKey: AppConstants.UserDefaults.songRequestMaxQueueSize)
        try await super.tearDown()
    }

    func testApproveNextFailsWithFullWhenLiveQueueIsFull() async {
        DefaultsStore.store.set(1, forKey: AppConstants.UserDefaults.songRequestMaxQueueSize)
        let queue = SongRequestQueue()
        let service = SongRequestService(queue: queue, musicController: MockAppleMusicController())
        defer { service.stopPlaybackMonitoring() }
        _ = queue.addApproved(makeTestRequestItem(title: "Queued", artist: "A", requesterUsername: "user1"))
        _ = queue.addPending(makeTestRequestItem(title: "Held", artist: "B", requesterUsername: "user2"))

        let delegate = AppDelegate()
        delegate.songRequestService = service

        let ack = await delegate.handleStreamDeckCommand(
            StreamDeckCommand(action: .approveNext, args: [:])
        )

        XCTAssertFalse(ack.ok)
        XCTAssertEqual(ack.error, "full")
        XCTAssertEqual(queue.pendingCount, 1, "The request stays pending for a later retry")
    }

    /// Mashing the key on a full queue must not repeat the same chat line for the
    /// same blocked request.
    func testRepeatedApproveOnFullQueueAnnouncesOnce() async {
        DefaultsStore.store.set(1, forKey: AppConstants.UserDefaults.songRequestMaxQueueSize)
        let queue = SongRequestQueue()
        let service = SongRequestService(queue: queue, musicController: MockAppleMusicController())
        defer { service.stopPlaybackMonitoring() }
        _ = queue.addApproved(makeTestRequestItem(title: "Queued", artist: "A", requesterUsername: "user1"))
        let held = makeTestRequestItem(title: "Held", artist: "B", requesterUsername: "user2")
        _ = queue.addPending(held)
        var messages: [String] = []
        service.sendChatMessage = { messages.append($0) }

        for _ in 0..<3 { _ = await service.approve(id: held.id) }

        XCTAssertEqual(messages.filter { $0.hasPrefix("Couldn't queue") }.count, 1)
        XCTAssertEqual(queue.pendingCount, 1, "The request stays pending")
    }

    func testApproveNextSucceedsWithRoom() async {
        DefaultsStore.store.set(5, forKey: AppConstants.UserDefaults.songRequestMaxQueueSize)
        let queue = SongRequestQueue()
        let service = SongRequestService(queue: queue, musicController: MockAppleMusicController())
        defer { service.stopPlaybackMonitoring() }
        _ = queue.addPending(makeTestRequestItem(title: "Held", artist: "B", requesterUsername: "user2"))

        let delegate = AppDelegate()
        delegate.songRequestService = service

        let ack = await delegate.handleStreamDeckCommand(
            StreamDeckCommand(action: .approveNext, args: [:])
        )

        XCTAssertTrue(ack.ok)
        XCTAssertEqual(queue.pendingCount, 0)
    }

    func testApproveNextFailsWithEmptyWhenNothingPending() async {
        let queue = SongRequestQueue()
        let service = SongRequestService(queue: queue, musicController: MockAppleMusicController())
        defer { service.stopPlaybackMonitoring() }

        let delegate = AppDelegate()
        delegate.songRequestService = service

        let ack = await delegate.handleStreamDeckCommand(
            StreamDeckCommand(action: .approveNext, args: [:])
        )

        XCTAssertFalse(ack.ok)
        XCTAssertEqual(ack.error, "empty")
    }
}
