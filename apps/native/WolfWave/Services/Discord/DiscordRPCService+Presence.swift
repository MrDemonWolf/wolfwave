//
//  DiscordRPCService+Presence.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-10-16.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit
import Foundation

/// Presence send path for ``DiscordRPCService``: clearing the card, the
/// rate-limited `SET_ACTIVITY` queue, retries after a rejection, and
/// refreshes when presence settings change.
extension DiscordRPCService {

    // MARK: - Presence Helpers

    /// Discord documents five presence updates per rolling 20 seconds.
    /// https://docs.discord.com/developers/events/gateway-events#update-presence
    /// Keep the budget across reconnects, but forget the previous socket's card.
    struct PresenceDelivery {
        private var sends: [ContinuousClock.Instant] = []
        var last: [String: Any]?

        mutating func remainingDelay(at now: ContinuousClock.Instant) -> Duration {
            sends.removeAll { $0.duration(to: now) >= .seconds(20) }
            guard sends.count >= 5, let first = sends.first else { return .zero }
            return now.duration(to: first.advanced(by: .seconds(20)))
        }

        mutating func record(_ activity: [String: Any], at now: ContinuousClock.Instant) {
            sends.append(now)
            last = activity
        }

        /// Gives back the slot charged at `instant` for a frame that never
        /// reached the socket, so Discord can't have counted it.
        mutating func refund(at instant: ContinuousClock.Instant) {
            if let index = sends.lastIndex(of: instant) { sends.remove(at: index) }
        }

        /// Ignore subsecond clock jitter when a settings refresh projects elapsed time.
        /// A changed duration, seek, button, badge or cover is still a new frame.
        static func matches(_ activity: [String: Any], _ previous: [String: Any]?) -> Bool {
            guard var previous else { return false }
            if let lhs = activity["timestamps"] as? [String: Int],
               let rhs = previous["timestamps"] as? [String: Int],
               let start = lhs["start"], let end = lhs["end"],
               let oldStart = rhs["start"], let oldEnd = rhs["end"],
               abs(Double(start) - Double(oldStart)) < 1_000,
               Double(end) - Double(start) == Double(oldEnd) - Double(oldStart) {
                previous["timestamps"] = lhs
            }
            return NSDictionary(dictionary: activity).isEqual(to: previous)
        }
    }

    /// A clear takes priority over queued artwork or track updates. Internally
    /// an empty dictionary means clear, nil means nothing is queued. On the
    /// wire a clear omits the activity key altogether.
    func performClearPresence(preservingLastPresence: Bool = false) async {
        if !preservingLastPresence { lastPresence = nil }
        guard state == .connected else { return }
        await sendActivityFrame([:])
    }

    /// Builds and sends a SET_ACTIVITY frame with the given track metadata.
    ///
    /// - Parameters:
    ///   - track: Song title.
    ///   - artist: Artist name.
    ///   - album: Album name (used as large image tooltip).
    ///   - playlist: Current Apple Music playlist name (empty if none / unknown).
    ///   - artworkURL: Optional iTunes artwork URL. If nil, falls back to a source-specific
    ///     asset uploaded in the Discord Developer Portal.
    ///   - duration: Total track duration in seconds (0 if unknown).
    ///   - elapsed: Elapsed time in seconds (0 if unknown).
    ///   - appleMusicURL: Target for the first button, if resolved.
    ///   - songLinkURL: Target for the second button, if resolved.
    ///   - isPaused: Shows the paused badge and drops timestamps.
    func sendPresenceActivity(
        track: String,
        artist: String,
        album: String,
        playlist: String,
        artworkURL: String?,
        duration: TimeInterval,
        elapsed: TimeInterval,
        appleMusicURL: String? = nil,
        songLinkURL: String? = nil,
        isPaused: Bool = false
    ) async {
        let activity = DiscordPresenceBuilder.buildActivity(
            track: track,
            artist: artist,
            album: album,
            playlist: playlist,
            artworkURL: artworkURL,
            duration: duration,
            elapsed: elapsed,
            appleMusicURL: appleMusicURL,
            songLinkURL: songLinkURL,
            isPaused: isPaused,
            defaults: DefaultsStore.store,
            now: Date()
        )

        await sendActivityFrame(activity)
    }

    /// Records the latest track snapshot (stamped with the current time) so
    /// settings changes and reconnects can re-send it.
    func cachePresence(
        track: String,
        artist: String,
        album: String,
        playlist: String,
        duration: TimeInterval,
        elapsed: TimeInterval,
        isPaused: Bool
    ) {
        lastPresence = LastPresence(
            track: track, artist: artist, album: album, playlist: playlist,
            duration: duration, elapsed: elapsed,
            isPaused: isPaused, capturedAt: Date()
        )
    }

    /// Keep only the latest intent. A return to the last sent card cancels
    /// an intervening queued change without writing the original card again.
    func sendActivityFrame(_ activity: [String: Any]) async {
        guard state == .connected, isEnabled || activity.isEmpty else { return }
        if PresenceDelivery.matches(activity, pendingActivity) { return }
        if PresenceDelivery.matches(activity, presenceDelivery.last) {
            cancelScheduledSend()
            return
        }
        if activity.isEmpty { cancelScheduledSend() }
        pendingActivity = activity
        presenceRetryUsed = false
        guard presenceSendTask == nil else { return }
        await flushPendingPresence(generation: connectionGeneration)
    }

    /// One cancellable wakeup, only while a changed card is waiting.
    private func schedulePendingPresence(after delay: Duration) {
        let generation = connectionGeneration
        presenceSendTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            await self?.flushPendingPresence(generation: generation)
        }
    }

    /// Check the budget again after waking. Charge every command, including
    /// retries and clears, before suspending for the nonce-matched reply, so a
    /// reentrant flush can't overspend. Refund it only when the frame never
    /// reached the socket; a written frame stays charged even without a reply,
    /// because Discord may have applied it.
    func flushPendingPresence(generation: UInt64, now: ContinuousClock.Instant = .now) async {
        guard !Task.isCancelled, generation == connectionGeneration, state == .connected,
              let activity = pendingActivity, isEnabled || activity.isEmpty else { return }
        presenceSendTask = nil
        let delay = presenceDelivery.remainingDelay(at: now)
        if delay > .zero {
            // On disable, disconnect immediately releases the activity. Never
            // hold the socket open or exceed the budget to send another clear.
            if isEnabled { schedulePendingPresence(after: delay) }
            return
        }
        if !activity.isEmpty, let lastActivitySentAt {
            let age = max(0, Date().timeIntervalSince(lastActivitySentAt))
            if age < presenceMinimumInterval {
                schedulePendingPresence(after: .seconds(presenceMinimumInterval - age))
                return
            }
        }

        pendingActivity = nil
        let nonce = UUID().uuidString
        lastActivityNonce = nonce
        lastActivitySentAt = Date()
        presenceDelivery.record(activity, at: now)
        var args: [String: Any] = ["pid": pid]
        if activity.isEmpty {
            Log.info("DiscordRPCService: Clearing the profile activity", category: .discord)
        } else {
            args["activity"] = activity
            let title = activity["details"] as? String ?? "(no title)"
            let kind = activity["timestamps"] == nil ? "no progress bar" : "playing"
            Log.info("DiscordRPCService: Sending activity \"\(title)\": \(kind)", category: .discord)
        }
        let outcome = await sendCommand(["cmd": "SET_ACTIVITY", "args": args, "nonce": nonce])
        if !outcome.written { presenceDelivery.refund(at: now) }
        if !outcome.succeeded, lastActivityNonce == nonce { presenceDelivery.last = nil }
    }

    private func cancelScheduledSend() {
        presenceSendTask?.cancel()
        presenceSendTask = nil
        pendingActivity = nil
    }

    /// Disconnect invalidates the last card and any outstanding reply.
    func cancelPendingPresence() {
        cancelScheduledSend()
        presenceDelivery.last = nil
        lastActivityNonce = nil
        lastActivitySentAt = nil
    }

    /// Invalid payload, command, permissions, or client ID cannot be fixed by
    /// re-sending the same activity on the same connection.
    nonisolated static func presenceRejectionIsFinal(_ code: Int?) -> Bool {
        guard let code else { return false }
        return [4000, 4002, 4006, 4007].contains(code)
    }

    /// A SET_ACTIVITY ERROR that arrived after the send already timed out.
    ///
    /// The idle pump is the only reader left once ``sendCommand(_:)`` keeps the
    /// socket. The nonce must still be the latest send, and a final code does
    /// not get the one retry.
    func handleLatePresenceRejection(nonce: String, code: Int?) {
        guard state == .connected, isEnabled else { return }
        Log.warn(
            "DiscordRPCService: Discord rejected SET_ACTIVITY (code \(code ?? 0))",
            category: .discord
        )
        guard nonce == lastActivityNonce else { return }
        let activity = presenceDelivery.last
        presenceDelivery.last = nil
        guard !Self.presenceRejectionIsFinal(code) else { return }
        guard let activity, !activity.isEmpty else { return }
        retryRejectedPresence(activity, nonce: nonce)
    }

    /// A rejected activity gets one delayed retry; newer updates own the pending slot.
    ///
    /// Called from ``sendCommand(_:)`` when Discord answers ERROR. Skipped
    /// when `nonce` is not the latest send, the retry was already used, a
    /// newer activity is pending, or there is no track to show.
    func retryRejectedPresence(_ activity: [String: Any], nonce: String) {
        guard isEnabled, state == .connected, lastPresence != nil,
              nonce == lastActivityNonce, !presenceRetryUsed, pendingActivity == nil else { return }
        presenceRetryUsed = true
        pendingActivity = activity
        schedulePendingPresence(after: .seconds(presenceMinimumInterval))
    }

    /// Re-sends the most recent presence with current settings applied.
    ///
    /// Called when `discordPresenceSettingsChanged` fires (e.g. user toggled a button
    /// in settings), after a connect, and after a link lookup. Re-uses cached
    /// `TrackLinks` via `ArtworkService.shared` so no network round-trip is
    /// required. With no snapshot, applies the no-track preference (idle or
    /// clear) instead.
    func refreshPresenceFromSettings(
        showIdleStatus: Bool = FeatureFlags.discordShowIdleStatus,
        clearWhilePaused: Bool = FeatureFlags.discordClearWhilePaused
    ) async {
        guard isEnabled, state == .connected else { return }
        guard let snap = lastPresence else {
            await sendNoTrackPresence(
                showIdleStatus: showIdleStatus,
                preservingLastPresence: false
            )
            return
        }
        if snap.isPaused && clearWhilePaused {
            await sendNoTrackPresence(
                showIdleStatus: showIdleStatus,
                preservingLastPresence: true
            )
            return
        }

        resolveLinksIfNeeded(track: snap.track, artist: snap.artist)
        // Recompute elapsed from the captured timestamp so the progress bar stays accurate.
        let drift = Date().timeIntervalSince(snap.capturedAt)
        let elapsed = snap.isPaused ? snap.elapsed : snap.duration > 0
            ? min(snap.elapsed + drift, snap.duration)
            : snap.elapsed

        let cached = ArtworkService.shared.cachedTrackLinks(track: snap.track, artist: snap.artist)
        await sendPresenceActivity(
            track: snap.track,
            artist: snap.artist,
            album: snap.album,
            playlist: snap.playlist,
            artworkURL: cached.artworkURL,
            duration: snap.duration,
            elapsed: elapsed,
            appleMusicURL: cached.trackViewURL,
            songLinkURL: cached.songLinkURL,
            isPaused: snap.isPaused
        )
    }

    /// Applies the current no-track preference after a display setting changes.
    func sendNoTrackPresence(
        showIdleStatus: Bool,
        preservingLastPresence: Bool
    ) async {
        if showIdleStatus {
            await performShowIdleStatus(preservingLastPresence: preservingLastPresence)
        } else {
            await performClearPresence(preservingLastPresence: preservingLastPresence)
        }
    }

    // Presence payload + playlist-resolution builders (buildActivity,
    // buildIdleActivity, resolveButton, buttonKeys, PlaylistDisplay,
    // resolvePlaylistDisplay, stateLine, smallText) live in
    // DiscordPresenceBuilder.swift.
}
