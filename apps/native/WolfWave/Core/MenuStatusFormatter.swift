//
//  MenuStatusFormatter.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-22.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

/// Pure formatting helpers for the tray menu's connection-status subtitles
/// and the song-request collapse threshold.
///
/// Extracted from `AppDelegate+MenuBar.swift` so the logic can be unit
/// tested without spinning up AppKit / NSStatusItem.
enum MenuStatusFormatter {

    // MARK: - Apple Music

    /// Status string for the "Apple Music" tray item.
    ///
    /// "Off" when tracking is switched off: the user turned it off, so
    /// "Paused" (which reads as temporary, or as Music being paused) would not
    /// be true.
    /// - Parameter trackingEnabled: Whether music tracking is currently on.
    static func musicStatus(trackingEnabled: Bool) -> String {
        trackingEnabled ? "Tracking" : "Off"
    }

    // MARK: - Twitch

    /// Status string for the "Twitch" tray item.
    /// - Parameters:
    ///   - isConnected: Whether the bot is connected to the broadcaster's channel.
    ///   - channelName: Persisted channel name, or `nil` if none is saved.
    ///   - isMuted: Whether the bot's chat replies are muted. Shown whenever
    ///     it is on: alone while connected ("Muted"), and after the
    ///     connection state otherwise ("Not connected · Muted"), so the row
    ///     never hides that the bot is offline.
    static func twitchStatus(isConnected: Bool, channelName: String?, isMuted: Bool = false) -> String {
        let base: String
        if isConnected, let channelName, !channelName.isEmpty {
            base = "@\(channelName)"
        } else if let channelName, !channelName.isEmpty {
            base = "Not connected"
        } else {
            base = "No channel set"
        }
        guard isMuted else { return base }
        return isConnected ? "Muted" : "\(base) · Muted"
    }

    // MARK: - Discord

    /// Discord IPC connection states surfaced in the tray, mirroring the
    /// Discord service's states (the tray builder maps them with a switch, and
    /// a missing service counts as disconnected). "Off" is not a state here;
    /// it comes from the `enabled` flag instead.
    enum DiscordState: String {
        case connected
        case connecting
        case disconnected
    }

    /// Status string for the "Discord" tray item.
    /// - Parameters:
    ///   - enabled: Whether Discord Rich Presence is enabled in settings.
    ///   - state: Current IPC connection state.
    static func discordStatus(enabled: Bool, state: DiscordState) -> String {
        guard enabled else { return "Off" }
        switch state {
        case .connected: return "Connected"
        case .connecting: return "Reconnecting\u{2026}"
        case .disconnected: return "Disconnected"
        }
    }

    // MARK: - OBS Overlay

    /// Status string for the "OBS Overlay" tray item.
    ///
    /// Counts open connections, not stream viewers, and leaves the port to
    /// Settings, where it can be copied. Says "connections", not "overlays":
    /// the Stream Deck plugin shares the same server, so the count includes it
    /// and an overlay-only claim would be untrue with just Stream Deck open.
    /// - Parameters:
    ///   - enabled: Whether the websocket / widget HTTP servers are on.
    ///   - clientCount: Authenticated websocket clients (overlays and Stream Deck).
    static func widgetsStatus(enabled: Bool, clientCount: Int) -> String {
        guard enabled else { return "Off" }
        switch clientCount {
        case ...0: return "No connections"
        case 1: return "1 connection"
        default: return "\(clientCount) connections"
        }
    }

    // MARK: - Song Requests

    /// Whether the tray menu should collapse the song-request section into a
    /// `Song Requests ▸` submenu rather than rendering rows inline.
    ///
    /// Threshold: queue has ≥2 pending, OR ≥1 pending with something already
    /// playing. Below that the flat layout reads more like a status line and
    /// avoids an unnecessary submenu hop.
    /// - Parameters:
    ///   - queueCount: Number of pending song requests.
    ///   - hasNowPlaying: Whether a request is currently playing.
    static func shouldCollapseSongRequests(queueCount: Int, hasNowPlaying: Bool) -> Bool {
        if queueCount >= 2 { return true }
        if hasNowPlaying && queueCount >= 1 { return true }
        return false
    }

    /// "Show Request Queue (2 to approve)…", or plain "Show Request Queue…"
    /// when nothing is waiting. Shared by the tray and the Dock menu, so both
    /// carry the same pending count.
    /// - Parameter pendingCount: Requests waiting for approval.
    static func requestQueueTitle(pendingCount: Int) -> String {
        pendingCount > 0
            ? "Show Request Queue (\(pendingCount) to approve)\u{2026}"
            : "Show Request Queue\u{2026}"
    }

    /// Menu title for a request waiting for approval: "Title · requester".
    static func approvalLabel(for item: SongRequestItem) -> String {
        "\(item.title) · \(item.requesterUsername)"
    }
}
