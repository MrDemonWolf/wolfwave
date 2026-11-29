//
//  StreamDeckPlaybackTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-11-28.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Testing

@testable import WolfWave

@MainActor
@Suite("Stream Deck Playback", .serialized, .isolatedSharedTestState)
struct StreamDeckPlaybackTests {

    @Test("Hold and Resume require a request service", arguments: [StreamDeckAction.holdQueue, .resumeQueue])
    func missingQueueService(action: StreamDeckAction) async {
        let delegate = AppDelegate()
        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: action, args: [:]))
        #expect(ack == .failure(action.rawValue, "unavailable"))
    }

    @Test("Skip starts the next request before Music's own queue")
    func skipPrioritizesRequest() async {
        let controller = MockAppleMusicController()
        let service = SongRequestService(queue: SongRequestQueue(), musicController: controller)
        defer { service.stopPlaybackMonitoring() }
        let delegate = AppDelegate()
        delegate.songRequestService = service
        let next = makeTestRequestItem(title: "Next", artist: "Artist", requesterUsername: "viewer")
        _ = service.queue.addApproved(next)

        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: .skip, args: [:]))

        #expect(ack == .success(.skip))
        #expect(service.queue.nowPlaying?.id == next.id)
        #expect(!controller.skipCalled)
    }

    @Test("Reject reports a busy player without announcing a removal")
    func busyReject() async {
        let queue = SongRequestQueue()
        let service = SongRequestService(queue: queue, musicController: MockAppleMusicController())
        defer { service.stopPlaybackMonitoring() }
        let delegate = AppDelegate()
        delegate.songRequestService = service
        let current = makeTestRequestItem(title: "Current", artist: "Artist", requesterUsername: "viewer")
        _ = queue.addApproved(current)
        queue.dequeue()
        service.isStartingPlayback = true
        var messages: [String] = []
        service.sendChatMessage = { messages.append($0) }

        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: .rejectCurrent, args: [:]))

        #expect(ack == .failure("reject_current", "busy"))
        #expect(queue.nowPlaying?.id == current.id)
        #expect(messages.isEmpty)
    }

    @Test("Reject announces only after Music accepts the replacement", arguments: [false, true])
    func rejectAcknowledgesPlayerResult(didPlay: Bool) async {
        let controller = MockAppleMusicController()
        let queue = SongRequestQueue()
        let service = SongRequestService(queue: queue, musicController: controller)
        defer { service.stopPlaybackMonitoring() }
        let delegate = AppDelegate()
        delegate.songRequestService = service
        let current = makeTestRequestItem(title: "Current", artist: "Artist", requesterUsername: "viewer")
        let replacement = makeTestRequestItem(title: "Next", artist: "Artist", requesterUsername: "second")
        _ = queue.addApproved(current)
        _ = queue.addApproved(replacement)
        queue.dequeue()
        controller.currentTrackID = "Current\tArtist"
        var messages: [String] = []
        service.sendChatMessage = { messages.append($0) }
        controller.targetedPlaybackHandler = { _, _ in
            #expect(messages.isEmpty)
            return didPlay
        }

        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: .rejectCurrent, args: [:]))

        #expect(ack == (didPlay ? .success(.rejectCurrent) : .failure("reject_current", "music")))
        #expect(queue.nowPlaying?.id == (didPlay ? replacement.id : current.id))
        #expect(messages.count == (didPlay ? 1 : 0))
    }
}
