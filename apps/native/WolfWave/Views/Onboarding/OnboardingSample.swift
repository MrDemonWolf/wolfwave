//
//  OnboardingSample.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation
import UserNotifications

/// The one made-up song every onboarding preview shows, plus each preview's
/// spoken label, so all of them stay in step.
///
/// It mirrors the demo song `UITestMode` plays ("Evening Signal" by "Demo
/// Artist" on "Demo Album"). It is invented and never the user's real track,
/// account, or channel. The derived values (`songReply`, `alertContent`) come
/// from the same code the app uses for real, so an example can never show
/// wording the app does not send.
///
/// Stays on the main actor (the module default) because `alertContent` calls
/// `NotificationService`.
enum OnboardingSample {

    // MARK: - Song

    /// Track title.
    static let title = "Evening Signal"
    /// Track artist.
    static let artist = "Demo Artist"
    /// Album title.
    static let album = "Demo Album"
    /// Playback position, in seconds (1:12).
    static let elapsed: TimeInterval = 72
    /// Track length, in seconds (3:38).
    static let duration: TimeInterval = 218

    // MARK: - Twitch

    /// The viewer who types `!song` in the chat example.
    static let viewerName = "night_owl"
    /// The account that replies. Matches the Twitch channel field placeholder,
    /// so it reads as "your channel", not a real one.
    static let channelName = "yourchannel"

    /// The exact `!song` reply chat receives for the sample song while it
    /// plays. The song.link suffix is left off because that option is off by
    /// default.
    static var songReply: String {
        StringFormatting.songReply(title: title, artist: artist, isPaused: false)
    }

    // MARK: - Overlay

    /// The sample song in the shape the overlay preview injects.
    static var widgetTrack: WidgetPreviewTrack {
        WidgetPreviewTrack(
            track: title,
            artist: artist,
            album: album,
            duration: duration,
            elapsed: elapsed
        )
    }

    // MARK: - Alerts

    /// The song-change banner content the app would post for the sample song:
    /// title "Now Playing", subtitle the track, body "artist · album".
    static var alertContent: UNMutableNotificationContent {
        NotificationService.makeSongChangeContent(track: title, artist: artist, album: album)
    }

    // MARK: - Accessibility Labels

    /// What VoiceOver reads for each preview. Every label starts with
    /// "Example:" so no preview is mistaken for a live connection, and none
    /// contains emoji or symbols such as "·" and "›", which VoiceOver can read
    /// out by name.
    enum Label {
        /// Welcome's flow diagram.
        static var welcome: String {
            "Example: \(song) plays in Apple Music, and WolfWave shows it in Twitch chat, "
                + "on your Discord profile, and on your stream overlay."
        }

        /// The Apple Music now-playing card.
        static var appleMusic: String {
            "Example: WolfWave reads \(song) from Apple Music."
        }

        /// The Discord profile card.
        static var discord: String {
            "Example: your Discord profile shows Listening to WolfWave, \(song)."
        }

        /// The Twitch chat exchange. Says "Playing:" where the reply shows
        /// "🐺 ▶️ Playing:", so VoiceOver does not read the emoji by name.
        static var twitch: String {
            "Example: a viewer types !song and your channel replies, Playing: \(song)."
        }

        /// The Twitch chat exchange while the `!song` switch is off: chat would
        /// get no reply, so the label says so instead of reading one.
        static var twitchCommandOff: String {
            "Example: a viewer types !song while it is off, so your channel does not reply with \(song)."
        }

        /// The stream overlay card.
        static var overlay: String {
            "Example: your stream overlay shows \(song)."
        }

        /// The macOS banner, read from the same content the banner shows. The
        /// body's " · " is spoken as a comma, since VoiceOver can read the dot
        /// out as "middle dot".
        static var alerts: String {
            let content = OnboardingSample.alertContent
            let body = content.body.replacingOccurrences(of: " · ", with: ", ")
            return "Example: a banner reads \(content.title), \(content.subtitle), \(body)."
        }

        /// Every step's main label, in step order. Lets tests check them all
        /// at once. `twitchCommandOff` is a variant of `twitch`, so it is left
        /// out to keep one label per step.
        static var all: [String] {
            [welcome, appleMusic, discord, twitch, overlay, alerts]
        }

        /// "Evening Signal by Demo Artist", shared by every label.
        private static var song: String {
            "\(OnboardingSample.title) by \(OnboardingSample.artist)"
        }
    }
}
