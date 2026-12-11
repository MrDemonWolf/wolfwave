//
//  SongRequestService+QueueControl.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-10-16.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

/// Held requests chat has already been told are blocked by a full queue.
///
/// Keeps ``SongRequestService/approve(id:)`` from repeating the same chat line
/// on every press while a request stays blocked (a mashed Stream Deck key, a
/// double-clicked Approve button). Keyed by request id, which is unique, so one
/// shared set is safe across service instances. Entries are dropped when the
/// request is approved, and pruned when it leaves the pending pen another way.
private enum FullQueueNotices {
    static var announced: Set<UUID> = []
}

/// Streamer and chat actions on the live queue: skip, vote-skip, clear,
/// boost, and the approval holding pen.
extension SongRequestService {

    // MARK: - Queue Control

    /// Skips the now-playing track and immediately starts the next queued
    /// request. Falls back to the drain policy (fallback playlist / autoplay /
    /// silence) when the queue empties.
    ///
    /// The current request is not discarded until its replacement has started
    /// and committed. A failed replacement leaves queue state intact.
    ///
    /// - Returns: What the skip did. Only ``SkipOutcome/drained`` means the
    ///   queue is really empty; ``SkipOutcome/busy`` and
    ///   ``SkipOutcome/retained`` mean nothing was skipped.
    @discardableResult
    func skip() async -> SkipOutcome {
        guard !Task.isCancelled else { return .retained }
        // Take the playback-transition guard so the auto-advance poll can't
        // interleave a second dequeue across the native playback await.
        guard !isPlaybackTransitioning else { return .busy }
        isStartingPlayback = true

        let result: SkipOutcome
        let generation = playbackGeneration
        guard !queue.isEmpty else {
            await skipCurrentRequestWhenQueueIsEmpty(generation: generation)
            isStartingPlayback = false
            await reconcilePendingClearIfNeeded()
            return .drained
        }

        if let next = await playNextInQueueUnguarded(generation: generation) {
            resetTakeoverTracking()
            resetRequestPlaybackTracking()
            Log.debug("SongRequestService: Skipped to \"\(next.title)\"", category: .songRequest)
            result = .started(next)
        } else if queue.isEmpty {
            // Unplayable items were dropped until nothing was left. The song
            // that was playing is still in Music. Advance off it; saying the
            // queue drained without doing that leaves the skipped song playing.
            await skipCurrentRequestWhenQueueIsEmpty(generation: generation)
            result = .drained
        } else {
            // The head was kept for a retry. Nothing was skipped.
            result = .retained
        }
        isStartingPlayback = false
        await reconcilePendingClearIfNeeded()
        return result
    }

    /// Finishes an explicit skip once nothing playable is left.
    ///
    /// A natural end of the queue still leaves Apple Music AutoPlay alone
    /// (``handleQueueEmptied()``). Skipping the request that is playing has to
    /// leave that track: the fallback playlist, otherwise `next track` when
    /// AutoPlay is on, otherwise stop. That matches a passed vote-skip.
    /// Hold mode and a closed Music.app only clear WolfWave's now-playing slot.
    func skipCurrentRequestWhenQueueIsEmpty(generation: Int) async {
        let fallback = DefaultsStore.store.string(
            forKey: AppConstants.UserDefaults.songRequestFallbackPlaylist) ?? ""
        let advanceInMusic = queue.nowPlaying != nil
            && fallback.isEmpty
            && !isHoldEnabled
            && isAutoplayWhenEmptyEnabled
            && musicController.isMusicAppRunning
        guard advanceInMusic else {
            isStartingPlayback = false
            await handleQueueEmptied()
            return
        }

        queue.clearNowPlaying()
        isPlayingFallback = false
        do {
            try await musicController.skipToNext()
        } catch {
            Log.warn(
                "SongRequestService: Skip could not advance Music: \(error)",
                category: .songRequest)
        }
        if generation != playbackGeneration {
            await stopPlaybackStartedBeforeClear()
        }
    }

    /// True while a playback transition owns Music.app: a request is being
    /// started (`isStartingPlayback`) or a native clear is running
    /// (`isNativeClearInFlight`).
    ///
    /// The one place that names those flags together. Callers that must not
    /// interleave a second Music.app mutation (``skip()``, ``skip(target:)``,
    /// the Stream Deck skip and reject paths) check this, so adding a third
    /// transition flag means extending this property and nothing else.
    var isPlaybackTransitioning: Bool {
        isStartingPlayback || isNativeClearInFlight
    }

    /// Notes an observed Music track change before AppDelegate dispatches any
    /// unstructured vote-manager work.
    ///
    /// Bumping the revision invalidates every ``PlaybackTarget`` captured before
    /// the change, so a vote opened on the old song can't skip the new one.
    /// Wraps on overflow; only equality matters.
    func notePlaybackTrackChanged() {
        playbackRevision &+= 1
    }

    /// Captures the exact Music track and current in-process revision for a new
    /// vote. The revision is rechecked after the snapshot await.
    ///
    /// - Returns: `nil` when Music is closed, the read failed, no track is loaded,
    ///   or the track changed while the snapshot was in flight.
    func capturePlaybackTarget() async -> PlaybackTarget? {
        let revision = playbackRevision
        guard let snapshot = await musicController.playbackSnapshot(),
              revision == playbackRevision,
              let trackKey = snapshot.trackKey,
              !trackKey.isEmpty
        else {
            return nil
        }
        return PlaybackTarget(trackKey: trackKey, revision: revision)
    }

    /// Skips only while Music.app still has `target` loaded.
    ///
    /// Queue policy is selected before the await, but neither the pending head
    /// nor now-playing/fallback state is committed until the controller's single
    /// PID-targeted AppleScript event reports that it performed the mutation.
    ///
    /// Action choice: the next queued request if any; otherwise, while a request
    /// is playing, the drain policy (fallback playlist, then autoplay-on as
    /// `next track`, then stop); otherwise a plain `next track` past the
    /// streamer's own song.
    ///
    /// - Returns: `true` when Music changed tracks and the queue state was
    ///   committed; `false` for a stale target, a busy or cancelled service, a
    ///   failed command, or a clear that landed during the command.
    @discardableResult
    func skip(target: PlaybackTarget) async -> Bool {
        guard !Task.isCancelled,
              target.revision == playbackRevision,
              !isPlaybackTransitioning
        else {
            return false
        }
        isStartingPlayback = true
        let generation = playbackGeneration

        let reservedItem = queue.peekNext()
        let action: TargetedPlaybackAction
        if let reservedItem {
            action = .request(reservedItem)
        } else if queue.nowPlaying != nil {
            let fallback = DefaultsStore.store.string(
                forKey: AppConstants.UserDefaults.songRequestFallbackPlaylist) ?? ""
            if !fallback.isEmpty, !isHoldEnabled {
                action = .fallbackPlaylist(name: fallback)
            } else if isAutoplayWhenEmptyEnabled, !isHoldEnabled {
                // Natural queue drain still leaves autoplay alone. A passed vote
                // must actively advance the voted request to the next Music item.
                action = .nextTrack
            } else {
                action = .stop
            }
        } else {
            action = .nextTrack
        }

        let didMutate: Bool
        do {
            guard !Task.isCancelled else {
                isStartingPlayback = false
                await reconcilePendingClearIfNeeded()
                return false
            }
            didMutate = try await musicController.performTargetedPlayback(
                action,
                ifCurrentTrackKeyEquals: target.trackKey)
        } catch {
            Log.debug(
                "SongRequestService: Target-bound vote-skip failed: \(error)",
                category: .songRequest)
            didMutate = false
        }

        // A successful Music mutation can synchronously trigger the monitor and
        // advance playbackRevision before this await resumes. The atomic script
        // already proved the target; only queue-clear generation remains valid
        // as a post-command gate.
        guard didMutate, generation == playbackGeneration
        else {
            if generation != playbackGeneration {
                await stopPlaybackStartedBeforeClear()
            }
            isStartingPlayback = false
            await reconcilePendingClearIfNeeded()
            return false
        }

        if let reservedItem {
            guard queue.commitNext(id: reservedItem.id) != nil else {
                await runCoalescedNativeClear()
                isStartingPlayback = false
                await reconcilePendingClearIfNeeded()
                return false
            }
            playAttemptCounts[reservedItem.id] = nil
            stoppedPollStreak = 0
            isPlayingFallback = false
        } else {
            queue.clearNowPlaying()
            if case .fallbackPlaylist = action {
                isPlayingFallback = true
            } else {
                isPlayingFallback = false
            }
        }

        resetTakeoverTracking()
        resetRequestPlaybackTracking()
        isStartingPlayback = false
        await reconcilePendingClearIfNeeded()
        return true
    }

    /// Removes queued, pending, and playing requests and clears the app-owned
    /// playlist. Music is stopped when requests or a playback transition exist;
    /// clearing an old playlist by itself leaves current playback alone.
    ///
    /// Invalidates any playback await already in flight. If that stale operation
    /// later succeeds, it observes the new generation and stops Music again.
    ///
    /// - Returns: Number of items that were in the queue before clearing.
    func clearQueue() async -> Int {
        await clearQueueAndRequestsPlaylist().count
    }

    /// Clears the request queue and the dedicated Apple Music playlist, returning
    /// whether both pieces of state were cleared successfully.
    func clearQueueAndRequestsPlaylist() async -> (count: Int, requestPlaylistCleared: Bool) {
        guard !Task.isCancelled else { return (0, false) }
        let shouldClearPlayer = queue.nowPlaying != nil
            || queue.count > 0
            || queue.pendingCount > 0
            || isPlaybackTransitioning
        playbackGeneration &+= 1
        let generation = playbackGeneration
        pendingClearReconciliationGeneration = nil
        let count = queue.clear()
        resetTakeoverTracking()
        resetRequestPlaybackTracking()
        playAttemptCounts.removeAll()
        isPlayingFallback = false

        let operation = beginNativeClear(stopMusic: shouldClearPlayer)
        await operation.task.value

        // Only the newest overlapping clear publishes completion. An older
        // waiter must not release the shared gate or reconcile state erased by a
        // later clear.
        guard generation == playbackGeneration else { return (count, false) }

        let requestPlaylistCleared: Bool
        do {
            try await musicController.clearRequestsPlaylist()
            requestPlaylistCleared = true
        } catch {
            requestPlaylistCleared = false
            Log.warn(
                "SongRequestService: Queue cleared, but the request playlist couldn't be cleared: "
                    + error.localizedDescription,
                category: .songRequest
            )
        }

        guard generation == playbackGeneration else { return (count, requestPlaylistCleared) }
        releaseNativeClear(operation.id)
        pendingClearReconciliationGeneration = generation
        await reconcilePendingClearIfNeeded()
        return (count, requestPlaylistCleared)
    }

    /// Bit-cheer boost: moves the cheerer's oldest queued request to the
    /// front, then starts it immediately when nothing from the request queue is
    /// playing (idle player or the fallback playlist is filling). Without this
    /// kick, a boost over a fallback playlist would silently sit until the
    /// fallback track happened to end. Returns the boosted item, or `nil` when
    /// the user has nothing queued or the feature is off.
    @discardableResult
    func boost(username: String) async -> SongRequestItem? {
        guard !Task.isCancelled else { return nil }
        guard isFeatureEnabled else { return nil }
        guard !Task.isCancelled else { return nil }
        guard let boosted = queue.boost(username: username) else { return nil }
        if musicController.isMusicAppRunning, !isHoldEnabled, queue.nowPlaying == nil {
            resetTakeoverTracking()
            guard !Task.isCancelled else { return boosted }
            await startImmediatelyIfIdle()
        }
        return boosted
    }

    // MARK: - Approval

    /// Number of requests waiting for approval.
    var pendingApprovalCount: Int { queue.pendingCount }

    /// Approve a held request: move it into the live queue and start it if idle.
    /// No-op (returns `nil`) when the ID is unknown or the queue is full.
    ///
    /// On a full queue the request stays in the pending pen and chat is told
    /// once that it's still pending; repeat approvals of the same blocked request
    /// stay quiet, so a mashed key or button can't spam chat. On success chat
    /// gets an "Approved" line.
    @discardableResult
    func approve(id: UUID) async -> SongRequestItem? {
        guard let (item, added) = queue.approvePending(id: id) else { return nil }
        guard added else {
            announceQueueFullOnce(for: item)
            return nil
        }
        FullQueueNotices.announced.remove(item.id)
        if musicController.isMusicAppRunning, !isHoldEnabled, queue.nowPlaying == nil {
            resetTakeoverTracking()
            await startImmediatelyIfIdle()
        }
        sendChatMessage?("Approved: \"\(item.title)\" by \(item.artist) (requested by \(item.requesterUsername))")
        return item
    }

    /// Posts the "queue is full" chat line for a blocked approval, at most once
    /// per held request while it stays blocked.
    ///
    /// Also prunes ids of requests that have left the pending pen (declined,
    /// cleared, or approved another way) so the shared set stays bounded.
    private func announceQueueFullOnce(for item: SongRequestItem) {
        FullQueueNotices.announced.formIntersection(queue.pending.map(\.id))
        guard FullQueueNotices.announced.insert(item.id).inserted else { return }
        sendChatMessage?(
            "Couldn't queue \"\(item.title)\". The queue is full. "
                + "Still pending; approve again once there's room."
        )
    }

    /// Reject a held request and drop it, posting a "Request declined" chat line.
    /// Returns the removed item, or `nil` when the ID is unknown.
    @discardableResult
    func reject(id: UUID) -> SongRequestItem? {
        guard let item = queue.declinePending(id: id) else { return nil }
        sendChatMessage?("Request declined: \"\(item.title)\" (\(item.requesterUsername))")
        return item
    }

    /// Drops the request that is playing right now and moves on, telling chat
    /// why so the requester isn't left wondering.
    ///
    /// Distinct from ``skip()``, which advances playback and says nothing: this
    /// is the streamer rejecting *this request*, and a silent removal reads to
    /// the requester like the bot ate their song.
    ///
    /// The chat line goes out after the skip, and only once the skip succeeded,
    /// so a failed skip never tells chat a request was removed. The order against
    /// "Now playing" holds because ``skip(target:)`` sends no chat itself, and
    /// this method resumes straight from it on the MainActor with no suspension
    /// point, so the poll can't announce the replacement before "Request removed".
    ///
    /// - Returns: The rejected item, or `nil` if playback did not advance.
    @discardableResult
    func rejectCurrent() async -> SongRequestItem? {
        guard let current = queue.nowPlaying, await skipPlayingRequest(current) else { return nil }
        sendChatMessage?(
            "Request removed: \"\(current.title)\" by \(current.artist) (\(current.requesterUsername))"
        )
        return current
    }

    /// Binds a manual request action to the current Music track. Leave the
    /// queue intact if the track changes or the player command fails.
    func skipPlayingRequest(_ current: SongRequestItem) async -> Bool {
        let expectedTrackKey = playingRequestTrackID ?? "\(current.title)\t\(current.artist)"
        guard let target = await capturePlaybackTarget(),
              target.trackKey == expectedTrackKey,
              queue.nowPlaying?.id == current.id else { return false }
        return await skip(target: target)
    }
}
