//
//  StringFormatting.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-06-04.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

/// Small, shared `String` shaping helpers for chat replies and UI labels.
///
/// Centralizes the truncation idioms that were duplicated across the Twitch
/// command replies (`!sr` not-found messages, bit-cheer fallbacks) so the
/// length cap and ellipsis live in one place instead of repeated inline
/// `count > 30 ? prefix(30) + "..."` expressions. Also owns the `!song` and
/// `!last` reply wording, which chat and the onboarding example both render.
nonisolated enum StringFormatting {

    /// Truncates `text` to `maxLength` characters, appending an ellipsis when it
    /// was shortened. Returns the original string when it already fits.
    ///
    /// Counts `Character`s, and the three-dot suffix is added on top of
    /// `maxLength`. For the hard Twitch limit use `truncatedForChat()` instead.
    ///
    /// Used for echoing a viewer's search query back into chat without letting a
    /// pasted wall of text blow past Twitch's message limit.
    static func truncatedWithEllipsis(_ text: String, maxLength: Int = 30) -> String {
        guard text.count > maxLength else { return text }
        return String(text.prefix(maxLength)) + "..."
    }

    // MARK: - Song Command Replies

    /// The `!song` reply body, before the optional song.link suffix:
    /// `🐺 ▶️ Playing: <title> by <artist>`, or `⏸️ Paused` while paused.
    ///
    /// The one source of this wording: `getCurrentSongInfo()` sends it to chat
    /// and the onboarding Twitch example renders it, so the two cannot drift.
    ///
    /// - Parameters:
    ///   - title: Track title.
    ///   - artist: Track artist.
    ///   - isPaused: `true` when the track is loaded but paused.
    /// - Returns: The reply text, without the song.link suffix.
    static func songReply(title: String, artist: String, isPaused: Bool) -> String {
        let verb = isPaused ? "⏸️ Paused" : "▶️ Playing"
        return "🐺 \(verb): \(title) by \(artist)"
    }

    /// The `!last` reply body, before the optional song.link suffix:
    /// `🐺 Previous: <title> by <artist>`.
    ///
    /// - Parameters:
    ///   - title: Previous track title.
    ///   - artist: Previous track artist.
    /// - Returns: The reply text, without the song.link suffix.
    static func lastSongReply(title: String, artist: String) -> String {
        "🐺 Previous: \(title) by \(artist)"
    }
}

// MARK: - Twitch Chat Truncation

nonisolated extension String {
    /// Length as Twitch counts it for the 500-character chat limit: Unicode
    /// scalars (code points), not `Character`s. The one measure every chat
    /// length check uses, so the editor, backup import, and send path agree.
    var chatLength: Int { unicodeScalars.count }

    /// Truncates the string so it fits within Twitch chat's 500-character
    /// per-message limit, appending the configured truncation suffix
    /// (`AppConstants.Twitch.messageTruncationSuffix`) when shortened.
    ///
    /// Shared by the bot command replies (`TrackInfoCommand`, `InfoCommand`,
    /// `SongListCommand`, custom commands) and `TwitchChatService`'s outbound
    /// send path.
    ///
    /// Twitch measures the limit in Unicode code points, not in what Swift
    /// calls a `Character`. A family emoji or a flag is one `Character` but
    /// several scalars, so a grapheme count let an emoji-heavy reply through
    /// that Twitch then rejected. The cut is still made on a `Character`
    /// boundary, so an emoji is never split into a broken half.
    ///
    /// - Returns: `self` when it fits, otherwise a prefix of whole `Character`s
    ///   plus the suffix whose `unicodeScalars` count does not exceed
    ///   `AppConstants.Twitch.maxMessageLength`.
    func truncatedForChat() -> String {
        let maxLen = AppConstants.Twitch.maxMessageLength
        guard chatLength > maxLen else { return self }
        let suffix = AppConstants.Twitch.messageTruncationSuffix
        let budget = max(maxLen - suffix.unicodeScalars.count, 0)

        var used = 0
        var end = startIndex
        for character in self {
            let cost = character.unicodeScalars.count
            guard used + cost <= budget else { break }
            used += cost
            end = index(after: end)
        }
        return String(self[..<end]) + suffix
    }
}
