//
//  DiscordPresenceBuilder.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-07-15.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

// MARK: - Discord Presence Builder

/// Pure, side-effect-free builders for the Discord Rich Presence `activity`
/// payloads. Extracted from ``DiscordRPCService`` so the socket actor stays
/// focused on I/O while these deterministic helpers can be unit-tested directly.
///
/// The type is `nonisolated` (matching ``DiscordPlaylistStyle``) so its statics
/// stay callable synchronously from the ``DiscordRPCService`` actor executor,
/// not the MainActor default.
nonisolated enum DiscordPresenceBuilder {

    // MARK: - Payload Builder (internal for testing)

    /// Builds the Discord `activity` payload dictionary from track metadata + user settings.
    ///
    /// Pure function. No socket I/O, no instance state. Exposed `internal` so unit
    /// tests can drive it directly with isolated `UserDefaults` suites.
    ///
    /// Empty text fields are omitted and one-character fields are padded to
    /// meet Discord's minimum. Timestamps are omitted while paused or when
    /// the duration is unknown.
    ///
    /// - Parameters:
    ///   - playlist: Current Apple Music playlist name (empty if none / unknown).
    ///   - artworkURL: Album art URL; `nil` falls back to the Apple Music art asset.
    ///   - duration: Track length in seconds; `0` means unknown (no timestamps).
    ///   - elapsed: Playback position in seconds at `now`.
    ///   - appleMusicURL: Target for button 1; `nil` or non-HTTPS drops the button.
    ///   - songLinkURL: Target for button 2; same rules as `appleMusicURL`.
    ///   - isPaused: Swaps the small badge to the pause asset and drops timestamps.
    ///   - defaults: Store the Discord settings are read from.
    ///   - now: Injected clock for deterministic timestamps in tests.
    /// - Returns: The `activity` dictionary for a `SET_ACTIVITY` command.
    static func buildActivity(
        track: String,
        artist: String,
        album: String,
        playlist: String = "",
        artworkURL: String?,
        duration: TimeInterval,
        elapsed: TimeInterval,
        appleMusicURL: String?,
        songLinkURL: String?,
        isPaused: Bool = false,
        defaults: UserDefaults,
        now: Date
    ) -> [String: Any] {
        let playlistDisplay = resolvePlaylistDisplay(
            playlist: playlist, album: album, defaults: defaults
        )
        let style = DiscordPlaylistStyle.resolved(
            from: defaults.string(forKey: AppConstants.UserDefaults.discordPlaylistStyle)
        )

        var activity: [String: Any] = [
            "type": AppConstants.Discord.listeningActivityType
        ]
        if let details = activityText(track) {
            activity["details"] = details
            // Details in the member list while playing. Fall back to the app
            // name when paused, idle or untitled.
            if !isPaused { activity["status_display_type"] = 2 }
        }
        let line = stateLine(artist: artist, playlist: playlistDisplay, style: style, isPaused: isPaused)
        if let state = activityText(line) {
            activity["state"] = state
        }

        let largeImage = artworkURL ?? AppConstants.Discord.artAssetAppleMusic
        // The small badge is the play / pause indicator: "play" while a song
        // plays, "pause" while paused (both uploaded to the Discord developer
        // portal under Rich Presence > Art Assets). Pausing also overrides the
        // tooltip. `large_image` is untouched, so album art still shows.
        let smallImageKey = isPaused ? AppConstants.Discord.artAssetPause : AppConstants.Discord.artAssetPlay
        let smallTextValue = isPaused ? "Paused" : smallText(playlist: playlistDisplay, style: style)
        var assets = [
            "large_image": largeImage,
            "small_image": smallImageKey,
            "small_text": smallTextValue
        ]
        if let album = activityText(album) { assets["large_text"] = album }
        activity["assets"] = assets

        // Discord has no native paused flag. Omitting `timestamps` stops the
        // live ticker on the client so it doesn't keep counting up past the
        // real elapsed value while the user is paused. Resumes will rebuild
        // the timestamps from the next non-paused update.
        if duration > 0, !isPaused, elapsed.isFinite, duration.isFinite {
            let nowEpoch = now.timeIntervalSince1970
            let start = nowEpoch - min(max(elapsed, 0), duration)
            let end = start + duration
            // `isFinite` above is not enough on its own. A finite `Double` runs
            // to ~1.8e308, and `Int(_: Double)` traps past `Int.max`, so a
            // nonsense duration reported by Music would crash the presence
            // update. 9e15 ms is exactly representable, comfortably under
            // `Int.max`, and roughly 285,000 years past the epoch.
            let maxEpochMilliseconds = 9e15
            activity["timestamps"] = [
                "start": Int(min(max(start * 1000, 0), maxEpochMilliseconds)),
                "end": Int(min(max(end * 1000, 0), maxEpochMilliseconds))
            ]
        }

        var buttons: [[String: String]] = []
        if let btn = resolveButton(index: 1, url: appleMusicURL, defaults: defaults) {
            buttons.append(btn)
        }
        if let btn = resolveButton(index: 2, url: songLinkURL, defaults: defaults) {
            buttons.append(btn)
        }
        if !buttons.isEmpty {
            activity["buttons"] = buttons
            // Only link a title to a destination the user already shares.
            // Neither track URL is an artist or playlist page for state_url.
            if activity["details"] != nil { activity["details_url"] = buttons.first?["url"] }
        }

        return activity
    }

    /// Discord text fields accept 2–128 characters. Preserve one-character
    /// metadata with a zero-width space, which doesn't change the rendered text.
    private static func activityText(_ value: String) -> String? {
        let capped = clipped(value.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !capped.isEmpty else { return nil }
        return capped.count == 1 ? capped + "\u{200B}" : capped
    }

    /// Keep whole grapheme clusters within Discord's text budget, including
    /// when a client counts UTF-16 units. Reserve the last unit for an ellipsis.
    private static func clipped(_ text: String, limit: Int = AppConstants.Discord.activityTextMaxLength) -> String {
        guard text.utf16.count > limit else { return text }
        var remaining = limit - 1
        let prefix = text.prefix { character in
            remaining -= character.utf16.count
            return remaining >= 0
        }
        return prefix + "…"
    }

    /// Builds the minimal opt-in "Idle" activity payload (no track, timestamps,
    /// or buttons). Pure function. No socket I/O, no instance state. Exposed
    /// `internal` so unit tests can assert its shape.
    static func buildIdleActivity() -> [String: Any] {
        // Large image is the WolfWave logo (not the Apple Music note) so the
        // idle marker is visually distinct from active playback, with Apple
        // Music demoted to the small source badge. Requires the `wolfwave` art
        // asset to be uploaded to the Discord portal.
        [
            "type": AppConstants.Discord.listeningActivityType,
            "details": AppConstants.Discord.idleDetails,
            "state": AppConstants.Discord.idleState,
            "assets": [
                "large_image": AppConstants.Discord.artAssetWolfWave,
                "large_text": "WolfWave",
                "small_image": AppConstants.Discord.artAssetAppleMusic,
                "small_text": AppConstants.Discord.idleSmallText
            ]
        ]
    }

    /// Resolves a button payload from settings + a candidate URL.
    ///
    /// Returns nil when buttons are disabled globally (`discordButtonsEnabled`)
    /// or for this index, the URL is missing or not a valid bounded HTTPS URL
    /// (`Preferences.normalizedHTTPSURL`), the index is not 1 or 2, or the
    /// label resolves to empty after trimming. Custom labels override defaults;
    /// empty stored label means "use the default". Labels are trimmed and
    /// truncated to `buttonLabelMaxLength` defensively.
    ///
    /// - Parameters:
    ///   - index: 1 or 2.
    ///   - url: Candidate button target.
    ///   - defaults: Store the button settings are read from.
    /// - Returns: A `["label": …, "url": …]` button, or `nil` to omit it.
    static func resolveButton(
        index: Int,
        url: String?,
        defaults: UserDefaults
    ) -> [String: String]? {
        guard (defaults.object(forKey: AppConstants.UserDefaults.discordButtonsEnabled) as? Bool)
                ?? AppConstants.UserDefaults.Defaults.discordButtonsEnabled,
              let sourceURL = url, let url = Preferences.normalizedHTTPSURL(sourceURL, maxLength: 512),
              !url.isEmpty, url.count <= 512 else { return nil }
        guard let keys = buttonKeys(for: index) else { return nil }

        // A missing key reads as the canonical default (on for both buttons).
        let defaultEnabled = index == 1
            ? AppConstants.UserDefaults.Defaults.discordButton1Enabled
            : AppConstants.UserDefaults.Defaults.discordButton2Enabled
        let enabled = (defaults.object(forKey: keys.enabled) as? Bool) ?? defaultEnabled
        guard enabled else { return nil }

        let stored = (defaults.string(forKey: keys.label) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = stored.isEmpty ? keys.defaultLabel : stored
        let truncated = clipped(resolved, limit: AppConstants.Discord.buttonLabelMaxLength)
        guard !truncated.isEmpty else { return nil }

        return ["label": truncated, "url": url]
    }

    /// Maps a button index to its enabled/label `UserDefaults` keys and default
    /// label. Returns nil for any index other than 1 or 2.
    private static func buttonKeys(
        for index: Int
    ) -> (enabled: String, label: String, defaultLabel: String)? {
        switch index {
        case 1:
            return (
                AppConstants.UserDefaults.discordButton1Enabled,
                AppConstants.UserDefaults.discordButton1Label,
                AppConstants.Discord.defaultButton1Label
            )
        case 2:
            return (
                AppConstants.UserDefaults.discordButton2Enabled,
                AppConstants.UserDefaults.discordButton2Label,
                AppConstants.Discord.defaultButton2Label
            )
        default:
            return nil
        }
    }

    // MARK: - Playlist Resolution

    /// The outcome of resolving the current playlist for presence display.
    enum PlaylistDisplay: Equatable, Sendable {
        /// Show the playlist's real name.
        case named(String)
        /// A playlist is active but the user opted not to reveal its name.
        case anonymous
    }

    /// Resolves how the current playlist should be displayed, or `nil` to hide it.
    ///
    /// Returns `nil` when the playlist feature is disabled, the name is empty, a
    /// generic container (`Library` / `Music` / `Apple Music`), or identical to
    /// the album, so the card never surfaces a non-playlist as a playlist.
    /// When `discordPlaylistShowName` is off, returns `.anonymous` so the
    /// listening context survives without leaking the playlist's name.
    static func resolvePlaylistDisplay(
        playlist: String,
        album: String,
        defaults: UserDefaults
    ) -> PlaylistDisplay? {
        guard defaults.bool(forKey: AppConstants.UserDefaults.discordPlaylistEnabled) else {
            return nil
        }

        let name = playlist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }

        let folded = name.lowercased()
        guard !AppConstants.Discord.genericPlaylistNames.contains(folded) else { return nil }
        guard folded != album.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }

        // Missing key defaults to revealing the name (true).
        let showName = (defaults.object(forKey: AppConstants.UserDefaults.discordPlaylistShowName) as? Bool)
            ?? AppConstants.UserDefaults.Defaults.discordPlaylistShowName
        return showName ? .named(name) : .anonymous
    }

    /// Builds the activity `state` line, appending the playlist for `.artistLine` style.
    ///
    /// Capped at `activityTextMaxLength`. With no artist, the playlist label
    /// stands alone (no leading separator).
    static func stateLine(
        artist: String,
        playlist: PlaylistDisplay?,
        style: DiscordPlaylistStyle,
        isPaused: Bool = false
    ) -> String {
        var parts = isPaused ? ["Paused"] : []
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if !artist.isEmpty { parts.append(artist) }
        if style == .artistLine, let playlist {
            switch playlist {
            case .named(let name): parts.append(name)
            case .anonymous: parts.append(AppConstants.Discord.playlistAnonymousLabel)
            }
        }
        return clipped(parts.joined(separator: AppConstants.Discord.playlistSeparator))
    }

    /// Builds the small-icon tooltip text, describing the playlist for `.iconTooltip` style.
    ///
    /// Falls back to "Apple Music" for any other style or when no playlist is shown.
    static func smallText(
        playlist: PlaylistDisplay?,
        style: DiscordPlaylistStyle
    ) -> String {
        guard style == .iconTooltip, let playlist else { return "Apple Music" }
        switch playlist {
        case .named(let name):
            let text = AppConstants.Discord.playlistTooltipPrefix
                + AppConstants.Discord.playlistSeparator + name
            return clipped(text)
        case .anonymous:
            return AppConstants.Discord.playlistAnonymousTooltip
        }
    }
}
