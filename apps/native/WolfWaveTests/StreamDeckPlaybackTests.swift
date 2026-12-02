//
//  StreamDeckPlaybackTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-11-29.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation
import Testing

@testable import WolfWave

@MainActor
@Suite("Stream Deck Playback", .serialized, .isolatedSharedTestState)
struct StreamDeckPlaybackTests {

    /// A playback transition that makes the request service refuse to act.
    enum Transition: Sendable {
        case startingPlayback, nativeClear
    }

    /// Wires an `AppDelegate` to a fresh service over `queue`. The caller must
    /// `defer { service.stopPlaybackMonitoring() }`.
    private func makeHarness(
        queue: SongRequestQueue = SongRequestQueue(),
        controller: MockAppleMusicController = MockAppleMusicController(),
        playbackOverride: ((SongRequestItem) async throws -> Void)? = nil
    ) -> (delegate: AppDelegate, service: SongRequestService) {
        let service = SongRequestService(
            queue: queue, musicController: controller, playbackOverride: playbackOverride)
        let delegate = AppDelegate()
        delegate.songRequestService = service
        return (delegate, service)
    }

    @Test(
        "Request-queue actions require a request service",
        arguments: [StreamDeckAction.holdQueue, .resumeQueue, .skip, .rejectCurrent]
    )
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

    @Test("Hold turns the queue on hold and Resume releases it", arguments: [
        (StreamDeckAction.holdQueue, true), (.resumeQueue, false)
    ])
    func holdAndResume(action: StreamDeckAction, expectedHold: Bool) async {
        let (delegate, service) = makeHarness()
        defer {
            service.stopPlaybackMonitoring()
            DefaultsStore.store.removeObject(forKey: AppConstants.UserDefaults.songRequestHoldEnabled)
        }
        await service.setHold(!expectedHold)
        #expect(service.isHoldEnabled == !expectedHold)

        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: action, args: [:]))

        #expect(ack == .success(action))
        #expect(service.isHoldEnabled == expectedHold)
    }

    @Test("Skip reports busy during a playback transition and changes nothing", arguments: [
        Transition.startingPlayback, .nativeClear
    ])
    func skipBusy(transition: Transition) async {
        let queue = SongRequestQueue()
        let controller = MockAppleMusicController()
        let (delegate, service) = makeHarness(queue: queue, controller: controller)
        defer { service.stopPlaybackMonitoring() }
        let waiting = makeTestRequestItem(title: "Waiting", artist: "Artist", requesterUsername: "viewer")
        _ = queue.addApproved(waiting)
        switch transition {
        case .startingPlayback:
            service.isStartingPlayback = true
        case .nativeClear:
            service.nativeClearOperation = (id: 1, task: Task {})
        }
        defer { service.nativeClearOperation = nil }

        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: .skip, args: [:]))

        #expect(ack == .failure("skip", "busy"))
        #expect(queue.nowPlaying == nil)
        #expect(queue.count == 1)
        #expect(!controller.playNowCalled && !controller.skipCalled)
    }

    @Test("Skip reports music and keeps the queue when the playing request's track can't be confirmed")
    func skipFailsWhenPlayingTrackIsUnknown() async {
        let queue = SongRequestQueue()
        let controller = MockAppleMusicController()
        let (delegate, service) = makeHarness(queue: queue, controller: controller)
        defer { service.stopPlaybackMonitoring() }
        let current = makeTestRequestItem(title: "Current", artist: "Artist", requesterUsername: "viewer")
        let next = makeTestRequestItem(title: "Next", artist: "Artist", requesterUsername: "second")
        _ = queue.addApproved(current)
        _ = queue.addApproved(next)
        queue.dequeue()
        controller.currentTrackID = nil

        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: .skip, args: [:]))

        #expect(ack == .failure("skip", "music"))
        #expect(queue.nowPlaying?.id == current.id)
        #expect(queue.count == 1)
    }

    @Test("Skip with nothing queued or playing advances Music's own queue")
    func skipFallsBackToMusicQueue() async {
        let controller = MockAppleMusicController()
        let (delegate, service) = makeHarness(controller: controller)
        defer { service.stopPlaybackMonitoring() }

        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: .skip, args: [:]))

        #expect(ack == .success(.skip))
        #expect(controller.skipCalled)
    }

    @Test("Skip reports empty, not music, when every queued request was unplayable")
    func skipDrainedReportsEmpty() async {
        let queue = SongRequestQueue()
        let (delegate, service) = makeHarness(queue: queue, playbackOverride: { _ in
            throw NSError(domain: "StreamDeckPlaybackTests", code: 1)
        })
        defer { service.stopPlaybackMonitoring() }
        _ = queue.addApproved(makeTestRequestItem(title: "Broken", artist: "Artist", requesterUsername: "viewer"))

        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: .skip, args: [:]))

        #expect(ack == .failure("skip", "empty"))
        #expect(queue.isEmpty)
    }

    @Test("Skip reports music when the next request is kept for a retry")
    func skipRetainedReportsMusic() async {
        let queue = SongRequestQueue()
        let (delegate, service) = makeHarness(queue: queue, playbackOverride: { _ in
            throw PlaybackError.commandFailed(command: "playNow", message: "timed out")
        })
        defer { service.stopPlaybackMonitoring() }
        let kept = makeTestRequestItem(title: "Kept", artist: "Artist", requesterUsername: "viewer")
        _ = queue.addApproved(kept)

        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: .skip, args: [:]))

        #expect(ack == .failure("skip", "music"))
        #expect(queue.items.map(\.id) == [kept.id])
    }

    @Test("Reject with nothing playing reports empty")
    func rejectWithNothingPlaying() async {
        let (delegate, service) = makeHarness()
        defer { service.stopPlaybackMonitoring() }

        let ack = await delegate.handleStreamDeckCommand(StreamDeckCommand(action: .rejectCurrent, args: [:]))

        #expect(ack == .failure("reject_current", "empty"))
    }

    @Test("Reject posts its chat line after the skip, not before")
    func rejectAnnouncesAfterSkip() async {
        let controller = MockAppleMusicController()
        let queue = SongRequestQueue()
        let (_, service) = makeHarness(queue: queue, controller: controller)
        defer { service.stopPlaybackMonitoring() }
        let current = makeTestRequestItem(title: "Current", artist: "Artist", requesterUsername: "viewer")
        _ = queue.addApproved(current)
        _ = queue.addApproved(makeTestRequestItem(title: "Next", artist: "Artist", requesterUsername: "second"))
        queue.dequeue()
        controller.currentTrackID = "Current\tArtist"
        var events: [String] = []
        service.sendChatMessage = { events.append("chat: \($0)") }
        controller.targetedPlaybackHandler = { _, _ in
            events.append("skip")
            return true
        }

        let rejected = await service.rejectCurrent()

        #expect(rejected?.id == current.id)
        #expect(events.count == 2)
        #expect(events.first == "skip")
        #expect(events.last?.hasPrefix("chat: Request removed") == true)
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
