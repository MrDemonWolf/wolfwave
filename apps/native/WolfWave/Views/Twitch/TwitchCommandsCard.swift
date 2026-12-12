//
//  TwitchCommandsCard.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-28.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit
import SwiftUI

/// Bot commands card for the Twitch settings pane.
///
/// Hosts the `!song`, `!last`, "Add a song.link", and `!wolfwave` controls
/// plus their per-command cooldown sliders, custom-alias text fields, and the
/// `!wolfwave` reply-style picker. Every control is disabled until Twitch is
/// connected with a valid sign-in. Extracted from
/// `SettingsView` so toggling any of its `@AppStorage` keys does not invalidate
/// the parent settings shell on each tap.
struct TwitchCommandsCard: View {

    // MARK: - Properties

    /// Shared Twitch state, read to gate the card on a live, authorized connection.
    /// Stored as a plain `let`: the Observation framework tracks property reads in
    /// `body` regardless, and this card never writes back, so `@Bindable` isn't needed.
    let viewModel: TwitchViewModel

    /// Starts the Twitch reconnect from the expired-sign-in notice. Wired by
    /// `SettingsView`; `nil` (previews) leaves the notice as a plain note.
    var onReconnect: (@MainActor () -> Void)?

    /// Commands can only fire when chat is connected and the sign-in hasn't expired.
    /// When false, every control is disabled and a lock banner explains why.
    private var twitchReady: Bool {
        viewModel.channelConnected && !viewModel.reauthNeeded
    }

    /// Lock-banner copy. The expired notice carries its own "Reconnect with
    /// Twitch" button under a "Twitch sign-in expired" title, so its message
    /// says what stopped. The disconnected line points "above" at the auth card.
    /// The split is rendered by ``TwitchConnectionNotice``.
    private let expiredMessage =
        "Chat commands are paused until you reconnect."
    /// Lock-banner copy for a disconnected (but not expired) account.
    private let disconnectedMessage =
        "Connect with Twitch above to let people use these chat commands."

    /// Apple Events automation grant for Music.app. `!song` / `!last` read the
    /// now-playing track through it, so a denial means those two commands return
    /// nothing even with Twitch connected. Seeded from the cheap cache, then
    /// refreshed with a live probe on appear / app reactivation.
    @State private var musicPermission: MusicPermissionState = MusicPermissionCache.read() ?? .unknown

    /// Surfaces the Apple Music access callout only when it's actionable: Twitch
    /// is fine (so the card isn't already blocked), automation is denied, and at
    /// least one now-playing command that depends on it is enabled. `!wolfwave`
    /// needs no Music access, so an all-`!wolfwave` setup never nags.
    private var needsMusicAccess: Bool {
        twitchReady
            && musicPermission == .denied
            && (currentSongCommandEnabled || lastSongCommandEnabled)
    }

    // MARK: - User Settings

    /// `!song` / `!currentsong` / `!nowplaying` switch. Unset reads as off; fresh installs get it on (`FreshInstallDefaults`).
    @AppStorage(AppConstants.UserDefaults.currentSongCommandEnabled)
    private var currentSongCommandEnabled = AppConstants.UserDefaults.Defaults.currentSongCommandEnabled

    /// `!last` / `!lastsong` / `!prevsong` switch. Unset reads as off; fresh installs get it on (`FreshInstallDefaults`).
    @AppStorage(AppConstants.UserDefaults.lastSongCommandEnabled)
    private var lastSongCommandEnabled = AppConstants.UserDefaults.Defaults.lastSongCommandEnabled

    /// Appends a song.link URL to `!song` and `!last` replies. Its row only
    /// shows while one of those commands is on.
    @AppStorage(AppConstants.UserDefaults.songCommandSongLinkEnabled)
    private var songCommandSongLinkEnabled = AppConstants.UserDefaults.Defaults.songCommandSongLinkEnabled

    // Cooldowns are in seconds: channel-wide ("global") and per viewer ("user").
    @AppStorage(AppConstants.UserDefaults.songCommandGlobalCooldown)
    private var songGlobalCooldown: Double = AppConstants.UserDefaults.Defaults.commandCooldown
    @AppStorage(AppConstants.UserDefaults.songCommandUserCooldown)
    private var songUserCooldown: Double = AppConstants.UserDefaults.Defaults.commandCooldown
    @AppStorage(AppConstants.UserDefaults.lastSongCommandGlobalCooldown)
    private var lastSongGlobalCooldown: Double = AppConstants.UserDefaults.Defaults.commandCooldown
    @AppStorage(AppConstants.UserDefaults.lastSongCommandUserCooldown)
    private var lastSongUserCooldown: Double = AppConstants.UserDefaults.Defaults.commandCooldown

    // Comma-separated extra triggers for each command.
    @AppStorage(AppConstants.UserDefaults.songCommandAliases)
    private var songCommandAliases = ""
    @AppStorage(AppConstants.UserDefaults.lastSongCommandAliases)
    private var lastSongCommandAliases = ""

    /// `!wolfwave` info command switch, with its own cooldowns, aliases, and
    /// reply style below.
    @AppStorage(AppConstants.UserDefaults.wolfwaveCommandEnabled)
    private var wolfwaveCommandEnabled = AppConstants.UserDefaults.Defaults.wolfwaveCommandEnabled
    @AppStorage(AppConstants.UserDefaults.wolfwaveCommandGlobalCooldown)
    private var wolfwaveGlobalCooldown: Double = AppConstants.UserDefaults.Defaults.commandCooldown
    @AppStorage(AppConstants.UserDefaults.wolfwaveCommandUserCooldown)
    private var wolfwaveUserCooldown: Double = AppConstants.UserDefaults.Defaults.commandCooldown
    @AppStorage(AppConstants.UserDefaults.wolfwaveCommandAliases)
    private var wolfwaveCommandAliases = ""
    /// `WolfWaveReplyStyle` raw value. Read through `snapped(to:fallback:)` so
    /// an unknown stored value can't reach the picker.
    @AppStorage(AppConstants.UserDefaults.wolfwaveCommandReplyStyle)
    private var wolfwaveReplyStyle = WolfWaveReplyStyle.default.rawValue

    /// Resolved reply text for the selected style, shown as a live preview.
    private var selectedWolfwaveMessage: String {
        (WolfWaveReplyStyle(rawValue: wolfwaveReplyStyle) ?? .default).message
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s6) {
            SectionHeaderWithStatus(
                title: "Bot commands",
                subtitle: "Choose which commands people can use in chat.",
                prominence: .section
            )

            TwitchConnectionNotice(
                isConnected: viewModel.channelConnected,
                reauthNeeded: viewModel.reauthNeeded,
                expiredMessage: expiredMessage,
                disconnectedMessage: disconnectedMessage,
                onReconnect: onReconnect
            )

            if needsMusicAccess {
                MusicPermissionBanner(
                    message: "WolfWave needs Apple Music automation access to read your now-playing track for !song and !last. Enable it in System Settings → Privacy & Security → Automation."
                )
            }

            VStack(spacing: 1) {
                CommandSettingRow(
                    title: "!song Command",
                    triggers: "!song  ·  !currentsong  ·  !nowplaying",
                    isOn: $currentSongCommandEnabled,
                    accessibilityLabel: "!song Command",
                    accessibilityIdentifier: "currentSongCommandToggle",
                    cooldown: .init(global: $songGlobalCooldown, user: $songUserCooldown),
                    aliases: $songCommandAliases,
                    aliasAccessibilityIdentifier: "songCommandAliases",
                    onChange: { enabled in
                        Log.debug("TwitchCommandsCard: !song \(enabled ? "enabled" : "disabled")", category: .twitch)
                    }
                )

                CommandSettingRow(
                    title: "!last Command",
                    triggers: "!last  ·  !lastsong  ·  !prevsong",
                    isOn: $lastSongCommandEnabled,
                    accessibilityLabel: "!last Command",
                    accessibilityIdentifier: "lastSongCommandToggle",
                    cooldown: .init(global: $lastSongGlobalCooldown, user: $lastSongUserCooldown),
                    aliases: $lastSongCommandAliases,
                    aliasPlaceholder: "e.g. ll, lp",
                    aliasAccessibilityIdentifier: "lastSongCommandAliases",
                    onChange: { enabled in
                        Log.debug("TwitchCommandsCard: !last \(enabled ? "enabled" : "disabled")", category: .twitch)
                    }
                )

                // A reply option for the two commands above, not a fourth
                // command: inset under !last so it reads as belonging to it.
                if currentSongCommandEnabled || lastSongCommandEnabled {
                    CommandSettingRow(
                        title: "Add a song.link to !song and !last",
                        triggers: "Replies get a link that opens in any music app",
                        isOn: $songCommandSongLinkEnabled,
                        accessibilityLabel: "Add a song.link to !song and !last",
                        accessibilityIdentifier: "songCommandSongLinkToggle"
                    )
                    .padding(.leading, DSSpace.s6)
                }

                CommandSettingRow(
                    title: "!wolfwave Command",
                    triggers: "!wolfwave  ·  what WolfWave is + where to get it",
                    isOn: $wolfwaveCommandEnabled,
                    accessibilityLabel: "!wolfwave Command",
                    accessibilityIdentifier: "wolfwaveCommandToggle",
                    cooldown: .init(global: $wolfwaveGlobalCooldown, user: $wolfwaveUserCooldown),
                    aliases: $wolfwaveCommandAliases,
                    aliasPlaceholder: "e.g. ww, app",
                    aliasAccessibilityIdentifier: "wolfwaveCommandAliases",
                    isLast: true,
                    onChange: { enabled in
                        Log.debug(
                            "TwitchCommandsCard: !wolfwave \(enabled ? "enabled" : "disabled")",
                            category: .twitch)
                    },
                    extra: { wolfwaveReply }
                )
            }
            .cardStyleUnpadded()
            .disabled(!twitchReady)

            HintRow("Cooldowns don't apply to you or your mods.")
        }
        .onAppear { probeMusicPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            probeMusicPermission()
        }
    }

    // MARK: - Music Permission

    /// Refreshes ``musicPermission`` with a live Apple Events probe. The probe is
    /// the documented tens-of-millisecond call, so it runs detached to keep the
    /// main thread free; the result is applied back on the main actor.
    private func probeMusicPermission() {
        Task {
            let state = await Task.detached(priority: .userInitiated) {
                MusicPermissionChecker.currentState()
            }.value
            musicPermission = state
        }
    }

    // MARK: - WolfWave Reply

    /// The `!wolfwave` reply-style picker plus a live preview of the exact chat
    /// message. Rendered in the command row's `extra` slot when the command is
    /// on; the surrounding ``CommandSettingRow`` owns the padding and divider.
    @ViewBuilder
    private var wolfwaveReply: some View {
        VStack(alignment: .leading, spacing: DSSpace.s2) {
            HStack(spacing: DSSpace.s2) {
                Text("Reply")
                    .sectionEyebrow()
                Spacer()
                Picker(
                    "Reply style",
                    selection: $wolfwaveReplyStyle.snapped(
                        to: WolfWaveReplyStyle.allCases.map(\.rawValue),
                        fallback: WolfWaveReplyStyle.default.rawValue)
                ) {
                    ForEach(WolfWaveReplyStyle.allCases) { style in
                        Text(style.label).tag(style.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(maxWidth: AppConstants.SettingsUI.inlineFieldMaxWidth)
                .accessibilityLabel("WolfWave reply style")
                .accessibilityIdentifier("wolfwaveReplyStyle")
            }

            // Live preview of exactly what viewers will see in chat. Labelled so
            // it reads as a sample, not an editable field.
            VStack(alignment: .leading, spacing: DSSpace.s1) {
                Text("Example reply")
                    .sectionEyebrow()

                Text(selectedWolfwaveMessage)
                    .font(.system(size: DSFont.Size.sm))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Example reply preview")
        }
    }
}

// MARK: - Preview

#Preview("Twitch Commands") {
    let connected = TwitchViewModel()
    connected.channelConnected = true
    return TwitchCommandsCard(viewModel: connected)
        .padding()
        .frame(width: 700)
}

#Preview("Twitch Commands - Not Connected") {
    TwitchCommandsCard(viewModel: TwitchViewModel())
        .padding()
        .frame(width: 700)
}

#Preview("Twitch Commands - Sign-in Expired") {
    let expired = TwitchViewModel()
    expired.reauthNeeded = true
    return TwitchCommandsCard(viewModel: expired, onReconnect: {})
        .padding()
        .frame(width: 700)
}
