//
//  SongRequestStrings.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

/// The words every song-request surface uses for the same queue states and
/// the same destructive action.
///
/// The Settings queue card, the Request Queue window, and the tray menu all
/// read from here, so "Needs Approval" in one place is never "Waiting for
/// approval" in another, and the Clear confirmation says the same true thing
/// wherever it is asked.
///
/// `nonisolated` so the strings and builders are usable (and unit-testable)
/// off the main actor.
nonisolated enum SongRequestStrings {

    // MARK: - Queue States

    /// Label for the request that is playing now.
    static let nowPlaying = "Now Playing"

    /// Label for requests waiting for the streamer's approval.
    static let needsApproval = "Needs Approval"

    /// Label for queued requests that play after the current one.
    static let upNext = "Up Next"

    /// Title shown when nothing is playing, queued, or waiting.
    static let emptyTitle = "No song requests yet"

    /// "Needs Approval (3)": the waiting-requests heading with its count.
    ///
    /// - Parameter count: Number of requests waiting for approval.
    static func needsApprovalTitle(count: Int) -> String {
        "\(needsApproval) (\(count))"
    }

    // MARK: - Clear Confirmation

    /// Title of the Clear Requests confirmation.
    static let clearConfirmationTitle = "Clear the queue and request playlist?"

    /// The destructive button in the Clear Requests confirmation.
    static let clearConfirmationAction = "Clear Requests"

    /// Body of the Clear Requests confirmation.
    ///
    /// Clearing stops Music playback only when there is something to clear
    /// (the service skips the stop for an empty queue), so the message says
    /// so only then. Unplayed channel-point requests are refunded either way.
    ///
    /// - Parameter isQueueEmpty: `true` when nothing is playing, queued, or
    ///   waiting for approval.
    static func clearConfirmationMessage(isQueueEmpty: Bool) -> String {
        if isQueueEmpty {
            return "This empties WolfWave Requests, including its shared playlist link. "
                + "Music keeps playing, and songs stay in your Apple Music library."
        }
        return "This clears queued, pending, and playing requests, stops Music playback, "
            + "and empties WolfWave Requests, including its shared playlist link. "
            + "Channel points for songs that haven't played are refunded. "
            + "Songs stay in your Apple Music library."
    }
}
