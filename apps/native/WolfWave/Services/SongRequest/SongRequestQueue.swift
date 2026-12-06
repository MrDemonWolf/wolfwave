//
//  SongRequestQueue.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-04-15.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation
import MusicKit
import SwiftUI

/// In-memory song request queue with per-user limits.
///
/// The queue is intentionally not persisted. Each stream session starts fresh.
/// MainActor-isolated (project default isolation); the `NSLock` is retained as a
/// defense-in-depth guard around the mutation methods. Consumers (the queue
/// settings view, `SongRequestService`, the overlay broadcast) refresh on the
/// `.songRequestQueueChanged` notification every mutator posts, rather than
/// observing it reactively, so this type does not adopt the `@Observable` macro.
///
/// Requester names are compared case-insensitively everywhere (limits,
/// fair-share rounds, boost, positions).
final class SongRequestQueue {
    // MARK: - Properties

    /// The ordered queue of pending song requests.
    private(set) var items: [SongRequestItem] = []

    /// Requests awaiting streamer approval (approval mode only). Empty when the
    /// `songRequestApprovalRequired` toggle is off, since requests go straight to
    /// `items` then.
    private(set) var pending: [SongRequestItem] = []

    /// The item currently being played from the queue (nil if none).
    private(set) var nowPlaying: SongRequestItem?

    /// Lock for thread-safe access to queue state.
    private let lock = NSLock()

    /// Called once for each channel-point request when its fate is known:
    /// `played` is `true` when it starts playing, `false` when it leaves the
    /// queue or the approval pen without playing (undo, remove, decline,
    /// clear, unplayable). Wired by `AppDelegate` so the redemption is
    /// fulfilled or refunded. Always called after the lock is released.
    var onPaidRequestSettled: ((SongRequestItem.ChannelPointRedemption, _ played: Bool) -> Void)?

    /// Reports each paid item in `items` to ``onPaidRequestSettled``.
    private func settlePaid(_ items: [SongRequestItem], played: Bool) {
        for item in items {
            if let redemption = item.channelPointRedemption {
                onPaidRequestSettled?(redemption, played)
            }
        }
    }

    /// Maximum number of items allowed in the queue. Read from preferences on
    /// every access, so a settings change applies to the next add. The same
    /// cap applies separately to the approval pen.
    var maxQueueSize: Int {
        Preferences.int(AppConstants.UserDefaults.songRequestMaxQueueSize, default: AppConstants.UserDefaults.Defaults.songRequestMaxQueueSize)
    }

    /// Maximum requests per user in the queue at one time.
    var perUserLimit: Int {
        Preferences.int(AppConstants.UserDefaults.songRequestPerUserLimit, default: AppConstants.UserDefaults.Defaults.songRequestPerUserLimit)
    }

    /// Whether new requests interleave round-robin (fair-share) instead of FIFO.
    var fairShareEnabled: Bool {
        Preferences.bool(AppConstants.UserDefaults.songRequestFairShare, default: AppConstants.UserDefaults.Defaults.songRequestFairShare)
    }

    /// Total number of items in the queue (not counting now-playing).
    var count: Int {
        lock.withLock { items.count }
    }

    /// Whether the queue is empty (no pending items).
    var isEmpty: Bool {
        lock.withLock { items.isEmpty }
    }

    // MARK: - Queue Operations

    /// Result of attempting to add a song to the queue.
    enum AddResult {
        /// Inserted. `position` is 1-based in the list it went into (the live
        /// queue, or the approval pen for ``addPending(_:)``).
        case added(position: Int)
        /// The list is at `max` items.
        case queueFull(max: Int)
        /// The requester already has `max` songs queued or playing.
        case userLimitReached(max: Int)
        /// The same song by the same requester is already queued, pending, or
        /// playing.
        case alreadyInQueue
    }

    /// Posts `.songRequestQueueChanged` with this queue as the object. Called
    /// after the lock is released so observers can read the queue.
    private func postQueueChanged() {
        NotificationCenter.default.post(name: .songRequestQueueChanged, object: self)
    }

    /// Add a song request to the queue.
    ///
    /// Goes at the tail, or at its fair-share / priority slot when those are on
    /// (see ``fairShareInsertIndex(for:)``). Checks, in order: capacity, the
    /// per-user limit (counting the requester's now-playing song), then
    /// duplicates. Posts `.songRequestQueueChanged` even when rejected.
    ///
    /// - Parameters:
    ///   - item: The song request to add.
    ///   - perUserLimitOverride: The effective per-user limit for this requester,
    ///     resolved from their roles by `SongRequestLimits`. When `nil`, the
    ///     global `perUserLimit` is used (legacy callers and tests).
    /// - Returns: The result indicating success or the reason for rejection.
    func add(_ item: SongRequestItem, perUserLimit perUserLimitOverride: Int? = nil) -> AddResult {
        let effectiveUserLimit = perUserLimitOverride ?? perUserLimit
        let result: AddResult = lock.withLock {
            // Check queue capacity
            guard items.count < maxQueueSize else {
                return .queueFull(max: maxQueueSize)
            }

            // Check per-user limit. Include the now-playing slot when it belongs
            // to the same requester so the total in-flight count stays at most
            // `effectiveUserLimit` rather than `effectiveUserLimit + 1`.
            let lowered = item.requesterUsername.lowercased()
            let nowPlayingCount = (nowPlaying?.requesterUsername.lowercased() == lowered) ? 1 : 0
            let userCount = items.filter { $0.requesterUsername.lowercased() == lowered }.count + nowPlayingCount
            guard userCount < effectiveUserLimit else {
                return .userLimitReached(max: effectiveUserLimit)
            }

            // Check for duplicate (same song by same user). The now-playing
            // slot counts too, mirroring the per-user limit above: a requester
            // shouldn't be able to immediately re-queue the song that's
            // currently playing for them.
            let isDuplicate = (nowPlaying?.isSameRequest(as: item) ?? false)
                || items.contains { $0.isSameRequest(as: item) }
            guard !isDuplicate else {
                return .alreadyInQueue
            }

            return insertRespectingCapacity(item)
        }
        postQueueChanged()
        return result
    }

    /// Fair-share (round-robin) insert index for a new item, assuming the lock is
    /// held. The new item's "round" is how many requests its requester already has
    /// queued (0 = their first). It slots after every item in earlier or equal
    /// rounds and before the first item in a later round, so everyone's Nth request
    /// plays before anyone's (N+1)th while FIFO order holds within a round.
    ///
    /// Sub/VIP priority (WW-43) applies *within* a round, not as a FIFO override: a
    /// priority item slots ahead of the non-priority items in its own round but
    /// stays behind earlier rounds and behind priority items already in that round.
    /// A non-priority item never jumps a priority item, so priority requests lead
    /// each round.
    private func fairShareInsertIndex(for item: SongRequestItem) -> Int {
        let lowered = item.requesterUsername.lowercased()
        let newRound = items.filter { $0.requesterUsername.lowercased() == lowered }.count
        var counts: [String: Int] = [:]
        for (index, existing) in items.enumerated() {
            let key = existing.requesterUsername.lowercased()
            let existingRound = counts[key, default: 0]
            counts[key] = existingRound + 1
            if existingRound > newRound { return index }
            if existingRound == newRound, item.isPriority, !existing.isPriority { return index }
        }
        return items.count
    }

    /// Inserts `item` at its fair-share position (or the tail) after a capacity
    /// check. Assumes `lock` is held. Returns `.queueFull` at capacity, else
    /// `.added(position:)`. Shared by `add(_:)` and `addApproved(_:)`.
    private func insertRespectingCapacity(_ item: SongRequestItem) -> AddResult {
        guard items.count < maxQueueSize else {
            return .queueFull(max: maxQueueSize)
        }
        let index: Int
        if fairShareEnabled {
            index = fairShareInsertIndex(for: item)
        } else if item.isPriority {
            index = items.firstIndex(where: { !$0.isPriority }) ?? items.count
        } else {
            index = items.count
        }
        items.insert(item, at: index)
        return .added(position: index + 1)
    }

    // MARK: - Approval Holding Pen

    /// Number of requests awaiting approval.
    var pendingCount: Int {
        lock.withLock { pending.count }
    }

    /// Add a request to the approval holding pen. Capacity-capped by
    /// `maxQueueSize`; dedups the same song by the same user. Per-user throttling
    /// is left to the upstream command cooldowns.
    ///
    /// Pending items are FIFO; fair-share and priority ordering apply only when
    /// an item is approved into the live queue (``addApproved(_:)``).
    /// ponytail: no per-user cap on pending; cooldowns + Clear All bound spam.
    @discardableResult
    func addPending(_ item: SongRequestItem) -> AddResult {
        let result: AddResult = lock.withLock {
            guard pending.count < maxQueueSize else {
                return .queueFull(max: maxQueueSize)
            }
            // Dedupe across the pending pen, the live queue, and now-playing, so a
            // song already queued/playing for a user can't be re-parked in pending
            // and later approved as a duplicate. Mirrors `add(_:)`.
            let isDuplicate = pending.contains { $0.isSameRequest(as: item) }
                || items.contains { $0.isSameRequest(as: item) }
                || (nowPlaying?.isSameRequest(as: item) ?? false)
            guard !isDuplicate else { return .alreadyInQueue }
            pending.append(item)
            return .added(position: pending.count)
        }
        postQueueChanged()
        return result
    }

    /// Transfers a held request only when the live queue has room, preserving
    /// its position and redemption when the streamer lowers the queue limit.
    func approvePending(id: UUID) -> (item: SongRequestItem, added: Bool)? {
        let result: (item: SongRequestItem, added: Bool)? = lock.withLock {
            guard let index = pending.firstIndex(where: { $0.id == id }) else { return nil }
            let item = pending[index]
            guard case .added = insertRespectingCapacity(item) else { return (item, false) }
            pending.remove(at: index)
            return (item, true)
        }
        if result?.added == true { postQueueChanged() }
        return result
    }

    /// Remove and return a pending item by ID (used when approving or declining
    /// it). Posts `.songRequestQueueChanged` only when something was removed.
    func takePending(id: UUID) -> SongRequestItem? {
        let item: SongRequestItem? = lock.withLock {
            guard let index = pending.firstIndex(where: { $0.id == id }) else { return nil }
            return pending.remove(at: index)
        }
        if item != nil { postQueueChanged() }
        return item
    }

    // MARK: - Two-Phase Playback

    /// Returns the current queue head without removing it.
    ///
    /// SongRequestService uses this as an optimistic reservation while Music.app
    /// starts playback. Keeping the item in place means a failed start cannot
    /// lose or reorder a viewer request.
    func peekNext() -> SongRequestItem? {
        lock.withLock { items.first }
    }

    /// Commits an optimistically reserved head after playback succeeds.
    ///
    /// The commit succeeds only while the same item is still first. A clear,
    /// remove, move, or boost during the playback await changes the head and
    /// makes this a no-op, allowing the service to stop the stale Music start
    /// without undoing the user's newer queue mutation.
    ///
    /// - Parameter id: Identifier captured by peekNext().
    /// - Returns: The committed now-playing item, or nil when the head changed.
    @discardableResult
    func commitNext(id: UUID) -> SongRequestItem? {
        let item: SongRequestItem? = lock.withLock {
            guard items.first?.id == id else { return nil }
            let item = items.removeFirst()
            nowPlaying = item
            return item
        }
        if let item {
            postQueueChanged()
            settlePaid([item], played: true)
        }
        return item
    }

    /// Removes an optimistically reserved head after a definitive playback
    /// failure. Like commitNext(id:), this never searches by ID: if a user
    /// reordered the queue during the await, their new order wins unchanged.
    ///
    /// - Parameter id: Identifier captured by peekNext().
    /// - Returns: The removed item, or nil when the head changed.
    @discardableResult
    func removeNext(id: UUID) -> SongRequestItem? {
        let item: SongRequestItem? = lock.withLock {
            guard items.first?.id == id else { return nil }
            return items.removeFirst()
        }
        if let item {
            postQueueChanged()
            settlePaid([item], played: false)
        }
        return item
    }

    /// Append an already-approved item to the live queue, checking only queue
    /// capacity. The streamer vetted it, so the per-user and duplicate gates that
    /// `add(_:)` enforces don't apply to a manual approval.
    @discardableResult
    func addApproved(_ item: SongRequestItem) -> AddResult {
        let result: AddResult = lock.withLock {
            insertRespectingCapacity(item)
        }
        postQueueChanged()
        return result
    }

    /// Remove and return the next item from the front of the queue.
    ///
    /// Sets `nowPlaying` to the dequeued item. Single-step alternative to the
    /// ``peekNext()`` / ``commitNext(id:)`` pair; the app's playback path uses
    /// the two-phase form, so this is used by tests.
    /// - Returns: The next song request, or nil if the queue is empty.
    @discardableResult
    func dequeue() -> SongRequestItem? {
        let item: SongRequestItem? = lock.withLock {
            guard !items.isEmpty else { return nil }
            let item = items.removeFirst()
            nowPlaying = item
            return item
        }
        if let item {
            postQueueChanged()
            settlePaid([item], played: true)
        }
        return item
    }

    /// Remove all items from the queue, the approval pen, and now-playing.
    ///
    /// - Returns: The number of live-queue items removed. Pending items and the
    ///   now-playing slot are cleared but not counted.
    @discardableResult
    func clear() -> Int {
        let (count, dropped): (Int, [SongRequestItem]) = lock.withLock {
            let count = items.count
            let dropped = items + pending
            items.removeAll()
            pending.removeAll()
            nowPlaying = nil
            return (count, dropped)
        }
        postQueueChanged()
        settlePaid(dropped, played: false)
        return count
    }

    /// Remove a specific item from the live queue by its ID. Pending items and
    /// now-playing are not searched. Posts `.songRequestQueueChanged` even when
    /// the ID was not found.
    func remove(id: UUID) {
        let removed: [SongRequestItem] = lock.withLock {
            let gone = items.filter { $0.id == id }
            items.removeAll { $0.id == id }
            return gone
        }
        postQueueChanged()
        settlePaid(removed, played: false)
    }

    /// Declines a request in the approval pen: removes it and reports a paid
    /// one as not played, so its points are refunded. Unlike
    /// ``takePending(id:)``, which approval also uses, this is final.
    ///
    /// - Returns: The declined item, or `nil` when the ID isn't pending.
    @discardableResult
    func declinePending(id: UUID) -> SongRequestItem? {
        let item = takePending(id: id)
        if let item { settlePaid([item], played: false) }
        return item
    }

    /// A requester's most recent request that hasn't started playing, from the
    /// live queue or the approval pen. Ties on `requestedAt` go to the one
    /// added later. Read-only; pair with ``removeWaiting(id:)``.
    ///
    /// - Parameter requester: Twitch login, compared case-insensitively.
    func latestWaiting(requester: String) -> SongRequestItem? {
        let lowered = requester.lowercased()
        return lock.withLock {
            (items + pending)
                .filter { $0.requesterUsername.lowercased() == lowered }
                .reduce(nil as SongRequestItem?) { latest, item in
                    guard let latest else { return item }
                    return item.requestedAt >= latest.requestedAt ? item : latest
                }
        }
    }

    /// Removes one waiting request (live queue or approval pen) by ID. The
    /// now-playing song is never touched. A head item mid-start is safe to
    /// remove: ``commitNext(id:)`` then no-ops and the service drops the stale
    /// start. Posts `.songRequestQueueChanged` only when something was removed.
    ///
    /// - Returns: The removed item, or `nil` when the ID isn't waiting.
    @discardableResult
    func removeWaiting(id: UUID) -> SongRequestItem? {
        let removed: SongRequestItem? = lock.withLock {
            if let index = items.firstIndex(where: { $0.id == id }) { return items.remove(at: index) }
            if let index = pending.firstIndex(where: { $0.id == id }) { return pending.remove(at: index) }
            return nil
        }
        if let removed {
            postQueueChanged()
            settlePaid([removed], played: false)
        }
        return removed
    }

    /// Removes the live-queue item at a 1-based position (the `#N` that `!queue`
    /// and `!myqueue` show). Posts `.songRequestQueueChanged` only on a removal.
    ///
    /// - Parameter position: 1-based position in the live queue.
    /// - Returns: The removed item, or `nil` when the position is out of range.
    @discardableResult
    func remove(atPosition position: Int) -> SongRequestItem? {
        let removed: SongRequestItem? = lock.withLock {
            guard position >= 1, position <= items.count else { return nil }
            return items.remove(at: position - 1)
        }
        if let removed {
            postQueueChanged()
            settlePaid([removed], played: false)
        }
        return removed
    }

    /// Reorders the live queue, as a drag in the Request Queue window does.
    /// Offsets are 0-based indices into ``items`` (SwiftUI's `onMove` shape).
    /// A head item mid-start that moves makes ``commitNext(id:)`` no-op, so the
    /// service drops that start and plays the new head. Fair-share and priority
    /// ordering apply only on insert; a manual move always wins.
    ///
    /// - Returns: `true` when the order changed.
    @discardableResult
    func move(fromOffsets source: IndexSet, toOffset destination: Int) -> Bool {
        let moved: Bool = lock.withLock {
            guard let last = source.last,
                  last < items.count,
                  destination >= 0,
                  destination <= items.count else { return false }
            let before = items.map(\.id)
            let picked = source.map { items[$0] }
            let insertAt = destination - source.filter { $0 < destination }.count
            for index in source.reversed() { items.remove(at: index) }
            items.insert(contentsOf: picked, at: insertAt)
            return items.map(\.id) != before
        }
        if moved { postQueueChanged() }
        return moved
    }

    /// Moves a live-queue request to the front ("Play Next").
    ///
    /// - Returns: `true` when it moved; `false` when it's already first or not queued.
    @discardableResult
    func moveToFront(id: UUID) -> Bool {
        let moved: Bool = lock.withLock {
            guard let index = items.firstIndex(where: { $0.id == id }), index > 0 else { return false }
            items.insert(items.remove(at: index), at: 0)
            return true
        }
        if moved { postQueueChanged() }
        return moved
    }

    /// Removes every queued and pending request from one requester. The
    /// now-playing song is left alone. Posts only when something was removed.
    ///
    /// - Parameter requester: Twitch login, compared case-insensitively.
    /// - Returns: The removed items, live queue first, in queue order.
    @discardableResult
    func removeAll(requester: String) -> [SongRequestItem] {
        let lowered = requester.lowercased()
        let removed: [SongRequestItem] = lock.withLock {
            let matches: (SongRequestItem) -> Bool = { $0.requesterUsername.lowercased() == lowered }
            let gone = items.filter(matches) + pending.filter(matches)
            items.removeAll(where: matches)
            pending.removeAll(where: matches)
            return gone
        }
        if !removed.isEmpty {
            postQueueChanged()
            settlePaid(removed, played: false)
        }
        return removed
    }

    /// Total length of the songs ahead of a 1-based live-queue position, in
    /// seconds. A song with no known length counts as
    /// ``assumedSongSeconds``.
    ///
    /// - Parameter position: 1-based position; `1` has nothing ahead of it.
    func secondsAhead(ofPosition position: Int) -> TimeInterval {
        lock.withLock {
            items.prefix(max(0, position - 1))
                .reduce(0) { $0 + ($1.durationSeconds ?? Self.assumedSongSeconds) }
        }
    }

    /// Length assumed for a song Apple Music gave no duration for (3:30).
    static let assumedSongSeconds: TimeInterval = 210

    /// Move a user's earliest pending request to the front of the queue. Used by
    /// the bit-cheer "boost" feature. Boosting the user's *oldest* queued request
    /// (the one they've waited on longest) matches "move me up" intuition better
    /// than jumping their newest addition ahead of it.
    ///
    /// Ignores fair-share and priority: the boosted item goes to index 0, ahead
    /// of everything.
    ///
    /// - Parameter username: Twitch username whose request should jump ahead.
    /// - Returns: The boosted item, or `nil` when the user has nothing queued.
    @discardableResult
    func boost(username: String) -> SongRequestItem? {
        let boosted: SongRequestItem? = lock.withLock {
            let lowered = username.lowercased()
            guard let index = items.firstIndex(where: {
                $0.requesterUsername.lowercased() == lowered
            }) else {
                return nil
            }
            let item = items.remove(at: index)
            items.insert(item, at: 0)
            return item
        }
        if boosted != nil { postQueueChanged() }
        return boosted
    }

    /// Get the queue positions for a specific user.
    ///
    /// - Parameter username: The Twitch username to look up.
    /// - Returns: Array of (position, item) tuples for this user's requests,
    ///   1-based, in queue order. Pending and now-playing are not included.
    func positions(for username: String) -> [(position: Int, item: SongRequestItem)] {
        lock.withLock {
            items.enumerated()
                .filter { $0.element.requesterUsername.lowercased() == username.lowercased() }
                .map { (position: $0.offset + 1, item: $0.element) }
        }
    }

    /// A user's requests still waiting for the streamer's approval, oldest first.
    ///
    /// - Parameter username: The Twitch login to look up (case-insensitive).
    /// - Returns: The matching pending items, in the order they arrived.
    func pendingItems(for username: String) -> [SongRequestItem] {
        lock.withLock {
            pending.filter { $0.requesterUsername.lowercased() == username.lowercased() }
        }
    }

    /// Returns up to `limit` upcoming items in queue order, for the overlay's
    /// queue ticker. `items` is already fair-share/priority ordered by
    /// `fairShareInsertIndex(for:)` at insertion time, so this is a plain
    /// prefix read, not a re-sort. An empty result is valid (queue is open).
    func upcoming(limit: Int = AppConstants.WebSocketServer.queueTickerMaxItems) -> [SongRequestItem] {
        lock.withLock { Array(items.prefix(limit)) }
    }

    /// Clear the now-playing state (e.g., when song finishes and queue is empty).
    /// Always posts `.songRequestQueueChanged`.
    func clearNowPlaying() {
        lock.withLock {
            nowPlaying = nil
        }
        postQueueChanged()
    }

}
