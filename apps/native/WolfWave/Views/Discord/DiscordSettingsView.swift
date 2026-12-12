//
//  DiscordSettingsView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-02-07.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit
import SwiftUI

/// Settings for Discord Rich Presence integration.
///
/// Cards, top to bottom (everything below Connection only shows once presence
/// is enabled and a client ID is configured):
///   1. **Connection**: header + status chip, enable toggle, not-configured banner.
///   2. **Buttons**: master toggle plus per-button enable + URL preview.
///   3. **Playlist**: show the source playlist, display style, name privacy.
///   4. **Behavior**: what the profile shows when stopped or paused.
///   5. **Preview**: mock Discord activity card driven by current settings.
///
/// The enable toggle posts `discordPresenceChanged`; every other setting change
/// is debounced into one `discordPresenceSettingsChanged` so `DiscordRPCService`
/// re-sends the presence with the new options. The preview reuses
/// `DiscordPresenceBuilder` so it can't disagree with the real payload.
struct DiscordSettingsView: View {
    // MARK: - User Settings

    /// Master Rich Presence switch.
    @AppStorage(AppConstants.UserDefaults.discordPresenceEnabled)
    var presenceEnabled = AppConstants.UserDefaults.Defaults.discordPresenceEnabled

    /// Master switch for both profile buttons.
    @AppStorage(AppConstants.UserDefaults.discordButtonsEnabled)
    var buttonsEnabled = AppConstants.UserDefaults.Defaults.discordButtonsEnabled

    /// "Listen on Apple Music" button.
    @AppStorage(AppConstants.UserDefaults.discordButton1Enabled)
    var button1Enabled = AppConstants.UserDefaults.Defaults.discordButton1Enabled

    /// Cross-service song.link button.
    @AppStorage(AppConstants.UserDefaults.discordButton2Enabled)
    var button2Enabled = AppConstants.UserDefaults.Defaults.discordButton2Enabled

    /// Include the source playlist in the presence.
    @AppStorage(AppConstants.UserDefaults.discordPlaylistEnabled)
    var playlistEnabled = AppConstants.UserDefaults.Defaults.discordPlaylistEnabled

    /// Show the real playlist name; off substitutes a generic label.
    @AppStorage(AppConstants.UserDefaults.discordPlaylistShowName)
    var playlistShowName = AppConstants.UserDefaults.Defaults.discordPlaylistShowName

    /// Where the playlist appears: on the state line or in the icon tooltip.
    @AppStorage(AppConstants.UserDefaults.discordPlaylistStyle)
    var playlistStyle: DiscordPlaylistStyle = .default

    /// Keep an idle "Listening to WolfWave" activity instead of clearing.
    @AppStorage(AppConstants.UserDefaults.discordShowIdleStatus)
    var showIdleStatus = AppConstants.UserDefaults.Defaults.discordShowIdleStatus

    /// Clear the track (rather than show it paused) while playback is paused.
    @AppStorage(AppConstants.UserDefaults.discordClearWhilePaused)
    var clearWhilePaused = AppConstants.UserDefaults.Defaults.discordClearWhilePaused

    // MARK: - State

    /// Section and status transitions collapse under Reduce Motion.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    /// Last known IPC state, from `discordStateChanged` plus a 10-second poll
    /// of the service (see `.task` in `body`).
    @State var connectionState: DiscordRPCService.ConnectionState = .disconnected

    /// Why the last connect attempt failed. Drives the status chip wording and
    /// the error banner, so a rejected handshake stops reading as "not running".
    @State var connectionFailure: DiscordRPCService.ConnectionFailure = .none
    /// Whether this build has a Discord client ID. Without one, presence can't
    /// be enabled and only the "Not configured" banner shows.
    @State var hasClientID = false
    /// Latest track for the preview and button URLs. Starts as `.sample`, which
    /// is never rendered as a track because `playbackMode` starts empty.
    @State var nowPlaying: NowPlayingSnapshot = .sample
    /// What the preview card represents, driven by live playback notifications.
    /// Seeded from Apple Music's running state on appear, then kept in sync by
    /// `.nowPlayingChanged` (track present / paused / nil) and the Discord
    /// connection state.
    @State private var playbackMode: DiscordPreviewCard.Mode = .stopped
    /// Height of the control column, so the pinned preview stops at its end.
    @State private var controlsHeight: CGFloat = 0
    /// How much of the pane scrolls under the toolbar.
    @Environment(\.settingsPaneTopInset) private var paneTopInset
    /// Pending debounced settings re-send; replaced on each change.
    @State private var settingsChangedTask: Task<Void, Never>?

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: AppConstants.SettingsUI.sectionSpacing) {
            Text("Share what you're playing on your Discord profile.")
                .fieldSubtitle()

            connectionSection
                .deepLinkSection("presence")
            if presenceEnabled && hasClientID {
                // Wide window: controls on the left, preview top-aligned on
                // the right, each column at least ~420pt. Narrower: one column
                // with the preview first, because it is the result of every
                // control below it. An earlier split at any width left two
                // cramped ~350pt columns with the preview floating halfway
                // down a much taller control column; the floor and the top
                // alignment are what prevent that.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: AppConstants.SettingsUI.sectionSpacing) {
                        controlSections
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        previewSection
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .pinnedWhileScrolling(
                                topInset: paneTopInset + DSSpace.s6,
                                within: controlsHeight
                            )
                    }
                    .frame(minWidth: DSDimension.Settings.twoColumnFloor)

                    VStack(alignment: .leading, spacing: AppConstants.SettingsUI.sectionSpacing) {
                        previewSection
                        controlSections
                    }
                }
            }
        }
        .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: presenceEnabled)
        .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: playlistEnabled)
        .onAppear {
            hasClientID = DiscordRPCService.resolveClientID() != nil
            refreshConnectionState()
            // Seed an honest empty state immediately, then ask the active source
            // to rebroadcast so a live/paused track populates within a poll tick.
            playbackMode = isAppleMusicRunning() ? .stopped : .musicClosed
            AppDelegate.shared?.refreshNowPlaying()
        }
        .task {
            // Re-read the live Discord connection on a cadence so the status chip
            // stays honest on its own (catches a missed state notification or a
            // drop while the pane sits open). Replaces the manual "Check Discord"
            // button. Auto-cancels when the pane goes away.
            while !Task.isCancelled {
                refreshConnectionState()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: Notification.Name.discordStateChanged
            )
        ) { notification in
            if let rawValue = notification.stateString {
                withMotionSafeAnimation(.easeInOut(duration: DSMotion.Duration.base), reduceMotion: reduceMotion) {
                    switch rawValue {
                    case "connected":   connectionState = .connected
                    case "connecting":  connectionState = .connecting
                    default:            connectionState = .disconnected
                    }
                    connectionFailure = (notification.errorMessage)
                        .flatMap(DiscordRPCService.ConnectionFailure.init(rawValue:)) ?? .none
                }
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: Notification.Name.nowPlayingChanged
            )
        ) { notification in
            updateNowPlaying(from: notification)
        }
        .onChange(of: buttonsEnabled) { _, _ in scheduleSettingsResend() }
        .onChange(of: button1Enabled) { _, _ in scheduleSettingsResend() }
        .onChange(of: button2Enabled) { _, _ in scheduleSettingsResend() }
        .onChange(of: playlistEnabled) { _, _ in scheduleSettingsResend() }
        .onChange(of: playlistShowName) { _, _ in scheduleSettingsResend() }
        .onChange(of: playlistStyle) { _, _ in scheduleSettingsResend() }
        .onChange(of: showIdleStatus) { _, _ in scheduleSettingsResend() }
        .onChange(of: clearWhilePaused) { _, _ in scheduleSettingsResend() }
    }

    /// Profile Buttons, Playlist, and the not-playing options, stacked. Its
    /// height bounds how far the preview beside it may travel while pinned.
    private var controlSections: some View {
        VStack(alignment: .leading, spacing: AppConstants.SettingsUI.sectionSpacing) {
            buttonsSection
                .deepLinkSection("buttons")
            playlistSection
                .deepLinkSection("playlist")
            behaviorSection
                .deepLinkSection("behavior")
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            controlsHeight = height
        }
    }

    // MARK: - Preview State

    /// The mode the preview card renders. Anything short of a live Discord
    /// connection wins over playback state, because there's no profile to show
    /// music on (see `connectionPreviewMode`). Otherwise the live playback mode
    /// is mapped through the two behavior toggles: a paused track can be
    /// hidden, and any "no track" state can fall back to the opt-in idle
    /// activity instead of an empty card.
    var previewMode: DiscordPreviewCard.Mode {
        if let connectionMode = Self.connectionPreviewMode(
            presenceEnabled: presenceEnabled,
            state: connectionState,
            failure: connectionFailure
        ) {
            return connectionMode
        }
        switch playbackMode {
        case .playing:
            return .playing
        case .paused:
            return clearWhilePaused ? clearedPreviewMode(whenMusicClosed: false) : .paused
        case .stopped:
            return clearedPreviewMode(whenMusicClosed: false)
        case .musicClosed:
            return clearedPreviewMode(whenMusicClosed: true)
        case .discordOffline, .discordUnavailable, .idleActivity:
            return playbackMode
        }
    }

    /// The preview mode the connection forces, or `nil` once Discord is
    /// connected and playback decides. Static so tests can pin the mapping.
    ///
    /// Only a recorded `.notRunning` failure (or presence switched off) says
    /// "Discord isn't running". Connecting, or a refused, blocked, or
    /// unconfigured connection, means Discord may well be open, so the card
    /// says it isn't connected instead of telling the user to open it.
    ///
    /// - Parameters:
    ///   - presenceEnabled: The "Show on Discord" switch.
    ///   - state: The last known IPC state.
    ///   - failure: Why the last connect attempt failed, if it did.
    /// - Returns: A connection empty state, or `nil` when connected.
    static func connectionPreviewMode(
        presenceEnabled: Bool,
        state: DiscordRPCService.ConnectionState,
        failure: DiscordRPCService.ConnectionFailure
    ) -> DiscordPreviewCard.Mode? {
        guard presenceEnabled else { return .discordOffline }
        switch state {
        case .connected:
            return nil
        case .connecting:
            return .discordUnavailable(failed: false)
        case .disconnected:
            switch failure {
            case .none:              return .discordUnavailable(failed: false)
            case .notRunning:        return .discordOffline
            case .handshakeRejected,
                 .socketUnavailable,
                 .notConfigured:     return .discordUnavailable(failed: true)
            }
        }
    }

    /// What the profile shows with no track: the opt-in idle activity, or the
    /// matching empty state.
    private func clearedPreviewMode(whenMusicClosed: Bool) -> DiscordPreviewCard.Mode {
        if showIdleStatus { return .idleActivity }
        return whenMusicClosed ? .musicClosed : .stopped
    }

    /// Preview header chip for `previewMode`. While Discord isn't connected it
    /// is the connection chip itself, so the pane gives one answer, not three.
    var previewStatus: StatusChip.Descriptor {
        switch previewMode {
        case .playing:
            return .init(text: "Live", color: DSColor.success, symbol: StatusChip.StateGlyph.on)
        case .paused:
            return .init(text: "Paused", color: DSColor.warning, symbol: StatusChip.StateGlyph.paused)
        case .stopped, .musicClosed, .idleActivity:
            return .init(text: "Idle", color: DSColor.neutral, symbol: StatusChip.StateGlyph.off)
        case .discordOffline, .discordUnavailable:
            return statusChip
        }
    }

    /// Every label `previewStatus` can return, so its chip keeps one width.
    static let previewStatusLabels = ["Live", "Paused", "Idle"] + statusChipLabels

    // MARK: - Playlist Preview Helpers

    /// Resolves the playlist for the preview using the same logic as the live presence.
    private var playlistDisplay: DiscordPresenceBuilder.PlaylistDisplay? {
        DiscordPresenceBuilder.resolvePlaylistDisplay(
            playlist: nowPlaying.playlist,
            album: nowPlaying.album,
            defaults: DefaultsStore.store
        )
    }

    /// The activity state line (line 2) as the live presence would render it.
    var previewStateLine: String {
        DiscordPresenceBuilder.stateLine(
            artist: nowPlaying.artist,
            playlist: playlistDisplay,
            style: playlistStyle,
            isPaused: previewMode == .paused
        )
    }

    /// The small-icon tooltip text, or nil when the playlist isn't shown there.
    var previewPlaylistTooltip: String? {
        guard previewMode == .playing, playlistStyle == .iconTooltip, playlistDisplay != nil else { return nil }
        return DiscordPresenceBuilder.smallText(playlist: playlistDisplay, style: playlistStyle)
    }

    /// Caption describing where the chosen style surfaces the playlist.
    var playlistStyleSubtitle: String {
        switch playlistStyle {
        case .artistLine:  return "Shown next to the artist"
        case .iconTooltip: return "Shown when hovering the app icon"
        }
    }

    // MARK: - Helpers

    /// The shared card heading: a 13pt semibold `.cardTitle()` (with the
    /// header trait) over a 12pt `.cardCaption()`. Every peer card on the pane
    /// uses it, Preview included, so none outranks the others.
    @ViewBuilder
    func cardHeader(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.s0) {
            Text(title)
                .cardTitle()
            Text(subtitle)
                .cardCaption()
        }
    }

    /// Every label `statusChip` can return, so the chip keeps one width.
    static let statusChipLabels = [
        "Off", "Connected", "Connecting",
        "Discord not running", "Refused", "Blocked", "Not configured"
    ]

    /// Connection status chip for the live view state.
    var statusChip: StatusChip.Descriptor {
        Self.connectionChip(presenceEnabled: presenceEnabled, state: connectionState, failure: connectionFailure)
    }

    /// Connection status chip. "Off" when the switch is off, the same word
    /// General uses. While enabled but disconnected it names the actual
    /// failure; with no failure recorded yet it reads "Connecting". Static so
    /// tests can pin the wording and the tint vocabulary, and `nonisolated` so
    /// General's `IntegrationDashboardView.Status` reuses it: both panes show
    /// the same word and tint for the same state.
    ///
    /// Tints follow `status-chip.md`: Discord simply not running is an
    /// expected absence (`.off` + neutral); a refused or blocked connection is
    /// a failure (`.error` + `DSColor.error`); a build with no Discord client
    /// ID is a setup problem, not a refusal (`.error` + `DSColor.warning`).
    ///
    /// - Parameters:
    ///   - presenceEnabled: The "Show on Discord" switch.
    ///   - state: The last known IPC state.
    ///   - failure: Why the last connect attempt failed, if it did.
    /// - Returns: The chip text, tint, and glyph.
    nonisolated static func connectionChip(
        presenceEnabled: Bool,
        state: DiscordRPCService.ConnectionState,
        failure: DiscordRPCService.ConnectionFailure
    ) -> StatusChip.Descriptor {
        guard presenceEnabled else {
            return .init(text: "Off", color: DSColor.neutral, symbol: StatusChip.StateGlyph.off)
        }
        let connecting = StatusChip.Descriptor(
            text: "Connecting", color: DSColor.warning, symbol: StatusChip.StateGlyph.starting
        )
        switch state {
        case .connected:
            return .init(text: "Connected", color: DSColor.success, symbol: StatusChip.StateGlyph.on)
        case .connecting:
            return connecting
        case .disconnected:
            // "Discord not running" used to be asserted for every failure,
            // including a rejected handshake with Discord open on screen.
            switch failure {
            case .none:
                return connecting
            case .notRunning:
                return .init(text: "Discord not running", color: DSColor.neutral, symbol: StatusChip.StateGlyph.off)
            case .handshakeRejected:
                return .init(text: "Refused", color: DSColor.error, symbol: StatusChip.StateGlyph.error)
            case .socketUnavailable:
                return .init(text: "Blocked", color: DSColor.error, symbol: StatusChip.StateGlyph.error)
            case .notConfigured:
                return .init(text: "Not configured", color: DSColor.warning, symbol: StatusChip.StateGlyph.error)
            }
        }
    }

    /// Builds a preview pill through the same `resolveButton` the live presence
    /// uses, so label overrides and URL validation (e.g. a `javascript:` URL
    /// is dropped) match exactly. Static for tests.
    ///
    /// - Returns: `nil` when the button is disabled or its URL is unusable.
    static func previewButton(
        index: Int,
        url: String?,
        defaults: UserDefaults
    ) -> DiscordPreviewCard.PreviewButton? {
        guard let button = DiscordPresenceBuilder.resolveButton(index: index, url: url, defaults: defaults),
              let label = button["label"], let url = button["url"] else { return nil }
        return .init(label: label, url: url)
    }

    /// Reads the service's actor-isolated state on a task. With no service
    /// (presence never started) the state is `.disconnected`.
    private func refreshConnectionState() {
        guard let service = AppDelegate.shared?.discordService else {
            connectionState = .disconnected
            return
        }
        Task { @MainActor in
            connectionState = await service.state
        }
    }

    /// Maps a `nowPlayingChanged` payload to the preview: a track updates
    /// `nowPlaying` (links come from the artwork cache only, never a fetch) and
    /// sets playing / paused; no track sets stopped or Music closed.
    private func updateNowPlaying(from notification: Notification) {
        let payload = notification.nowPlaying
        guard let track = payload.track, let artist = payload.artist else {
            // No track in the payload: playback stopped, or Apple Music quit.
            // Mirror the live presence, which clears the profile in both cases.
            withMotionSafeAnimation(.easeInOut(duration: DSMotion.Duration.base), reduceMotion: reduceMotion) {
                playbackMode = isAppleMusicRunning() ? .stopped : .musicClosed
            }
            return
        }
        let album = payload.album ?? ""
        let playlist = payload.playlist ?? ""
        let links = ArtworkService.shared.cachedTrackLinks(track: track, artist: artist)
        // The service resolves metadata separately from the image download. Keep
        // the previous cover during that lookup, but clear a completed miss.
        let artworkPending = !ArtworkService.shared.hasAttemptedTrackLinks(track: track, artist: artist)
        nowPlaying = NowPlayingSnapshot(
            track: track,
            artist: artist,
            album: album,
            playlist: playlist,
            artworkURL: links.artworkURL ?? (artworkPending ? nowPlaying.artworkURL : nil),
            appleMusicURL: links.trackViewURL,
            songLinkURL: links.songLinkURL
        )
        withMotionSafeAnimation(.easeInOut(duration: DSMotion.Duration.base), reduceMotion: reduceMotion) {
            playbackMode = payload.isPaused ? .paused : .playing
        }
    }

    /// `true` when Apple Music is currently running, used to tell a stopped
    /// track apart from a quit app for the preview's empty state.
    private func isAppleMusicRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.apple.Music"
        }
    }

    /// Posts `discordPresenceChanged` so the app delegate connects or
    /// disconnects Rich Presence.
    func notifyPresenceSettingChanged(enabled: Bool) {
        NotificationCenter.default.postEnabled(.discordPresenceChanged, enabled: enabled)
    }

    /// Debounce notification by 300ms so rapid typing/toggling doesn't spam the socket.
    private func scheduleSettingsResend() {
        settingsChangedTask?.cancel()
        settingsChangedTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            NotificationCenter.default.post(
                name: Notification.Name.discordPresenceSettingsChanged,
                object: nil
            )
        }
    }
}

// MARK: - NowPlayingSnapshot

/// Lightweight view-local snapshot of the currently playing track for previewing.
struct NowPlayingSnapshot {
    let track: String
    let artist: String
    let album: String
    let playlist: String
    /// Cached links for the track (`ArtworkService.cachedTrackLinks`); each is
    /// `nil` until that lookup has completed for this track.
    let artworkURL: String?
    let appleMusicURL: String?
    let songLinkURL: String?

    /// Placeholder used before the first track arrives. Invented track with a
    /// wolf-species "artist", like every other demo: never real music metadata.
    static let sample = NowPlayingSnapshot(
        track: "Moonlit Howl",
        artist: "Arctic Wolf",
        album: "Tundra Sessions",
        playlist: "Chill Saturday",
        artworkURL: nil,
        appleMusicURL: nil,
        songLinkURL: nil
    )
}

// MARK: - Preview

// Shows whatever the stored switch says: "Off" with presence off, or
// "Connecting" / the recorded failure with it on and no Discord connection.
#Preview("Not connected") {
    DiscordSettingsView()
        .padding()
        .frame(width: 600)
}

#Preview("Connected") {
    let view = DiscordSettingsView()
    return view
        .padding()
        .frame(width: 600)
        .onAppear {
            NotificationCenter.default.postDiscordState("connected")
        }
}
