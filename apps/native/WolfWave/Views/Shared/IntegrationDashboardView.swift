//
//  IntegrationDashboardView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-07.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// General-pane dashboard: one row per integration (Twitch chat, Discord
/// profile, Stream Widgets) with a brand glyph, a status chip, one plain line
/// of detail, and "Configure ›".
///
/// The chips report **connections**, never what an audience can see. A
/// connected Discord session does not mean a song is showing on the profile,
/// and a running widget server does not mean OBS loaded the browser source.
/// Keep the copy inside that limit: say what WolfWave knows, then point at the
/// pane that can check the rest.
///
/// The view holds no integration state. `MusicMonitorSettingsView` passes each
/// service's live state in, `Status` turns it into chip + subtitle, and
/// "Configure ›" routes back through `configure`. The one exception is the
/// widget page's bind failure (`WebSocketServerService.widgetHTTPFailed`),
/// which the view reads itself on each server-state notification.
///
/// Rows pad by `AppConstants.SettingsUI.cardPadding`, like every other card
/// row. At narrow widths a row stacks, and its chip and "Configure ›" move
/// into the text column, so they keep the title's left edge.
struct IntegrationDashboardView: View {

    /// Streamer Mode masks the Twitch channel and widget URL in the subtitles.
    @AppStorage(AppConstants.UserDefaults.streamerModeEnabled)
    private var streamerMode = false

    @AppStorage(AppConstants.UserDefaults.twitchBotMuted)
    private var twitchBotMuted = AppConstants.UserDefaults.Defaults.twitchBotMuted

    /// Whether the widget page server gave up binding its port while the
    /// WebSocket listener is fine. `ServerState` cannot carry this, so the
    /// view re-reads the service's snapshot on every server-state notification.
    @State private var widgetServerFailed = AppDelegate.shared?.websocketServer?.widgetHTTPFailed ?? false

    // MARK: - Inputs

    /// Whether the Twitch chat bot is connected.
    var twitchConnected: Bool
    /// Channel login shown as `@channel`; masked under Streamer Mode.
    var twitchChannel: String?
    /// The "Show on Discord" switch. Off outranks the connection state, so a
    /// switched-off integration never reads as a failed connection.
    var discordEnabled: Bool
    /// Discord IPC connection lifecycle.
    var discordState: DiscordRPCService.ConnectionState
    /// Why the last Discord connect attempt failed, so a disconnected row
    /// reads the same as the Discord pane ("Refused", "Discord not running").
    var discordFailure: DiscordRPCService.ConnectionFailure = .none
    /// Lifecycle of the server behind Stream Widgets.
    var serverState: WebSocketServerService.ServerState
    /// Browser-source link, shown only while the server is listening; masked
    /// under Streamer Mode. Pass `WidgetLink.loopback` so custom ports show.
    var widgetURL: String
    /// Music Automation permission is denied. Every row switches to a Paused
    /// chip and explains why.
    var permissionPaused: Bool = false
    /// The "Sync Music" setting. Off clears the song from Discord and the
    /// widget, so those two rows show Paused instead of a green chip. Twitch
    /// stays as is: its chat commands and paid requests still work.
    var trackingEnabled: Bool = true

    /// Routes to a specific Settings section when "Configure ›" is tapped.
    var configure: (Section) -> Void = { _ in }

    /// The settings destination behind each row's "Configure ›" button.
    enum Section { case twitch, discord, obs }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s3) {
            SectionHeaderWithStatus(
                title: "Integrations",
                subtitle: "Connection status and setup.",
                prominence: .section
            )

            VStack(spacing: 0) {
                row(
                    icon: brandIcon("TwitchLogo", fallback: "bubble.left.fill", color: AppConstants.Brand.twitch),
                    name: "Twitch chat",
                    status: twitchStatus,
                    action: { configure(.twitch) }
                )
                Divider().padding(.leading, Self.dividerInset)
                row(
                    icon: brandIcon("DiscordLogo", fallback: "headphones", color: AppConstants.Brand.discord),
                    name: "Discord profile",
                    status: Status.discord(
                        enabled: discordEnabled,
                        state: discordState,
                        failure: discordFailure,
                        permissionPaused: permissionPaused,
                        trackingEnabled: trackingEnabled
                    ),
                    action: { configure(.discord) }
                )
                Divider().padding(.leading, Self.dividerInset)
                row(
                    icon: Image(systemName: "tv.badge.wifi")
                        .font(.system(size: DSFont.Size.md, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: Self.iconColumnWidth),
                    name: "Stream Widgets",
                    status: widgetStatus,
                    action: { configure(.obs) }
                )
            }
            .cardStyleUnpadded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .websocketServerStateChanged)) { _ in
            widgetServerFailed = AppDelegate.shared?.websocketServer?.widgetHTTPFailed ?? false
        }
    }

    // MARK: - Row

    /// Width of the icon column. Brand assets and SF Symbol fallbacks differ in
    /// natural width, so every row pins its icon to this column.
    private static let iconColumnWidth: CGFloat = 22

    /// Leading inset of the hairline between rows: card padding, the icon
    /// column, and the icon-to-text gap. The line starts at the text column.
    private static let dividerInset: CGFloat = AppConstants.SettingsUI.cardPadding + iconColumnWidth + DSSpace.s4

    /// Builds a single integration row: brand icon, name + subtitle, status
    /// chip, and a "Configure" affordance that opens the corresponding
    /// settings pane.
    ///
    /// Wide rows put everything on one line. Narrow rows keep the icon on the
    /// left and stack the chip and "Configure" under the text, inside the text
    /// column, so the controls share the title's left edge.
    ///
    /// - Parameters:
    ///   - icon: View rendering the brand or fallback icon.
    ///   - name: Human-readable integration name (Twitch, Discord, etc.).
    ///   - status: Resolved chip and the line shown below the name.
    ///   - action: Closure invoked when the configure button is pressed.
    @ViewBuilder
    private func row<Icon: View>(
        icon: Icon,
        name: String,
        status: Status,
        action: @escaping () -> Void
    ) -> some View {
        let details = VStack(alignment: .leading, spacing: DSSpace.s0) {
            Text(name)
                .font(.system(size: DSFont.Size.base, weight: .medium))
            Text(status.subtitle)
                .font(.system(size: DSFont.Size.sm))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        let chip = StatusChip(status.chip, sizingLabels: Status.allLabels)
        let configureButton = Button(action: action) {
            HStack(spacing: DSSpace.s0) {
                Text("Configure")
                Image(systemName: "chevron.right")
                    .font(.system(size: DSFont.Size.xs, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .font(.system(size: DSFont.Size.body))
        }
        .buttonStyle(.borderless)
        .pointerCursor()
        .accessibilityLabel("Configure \(name)")

        ViewThatFits(in: .horizontal) {
            HStack(spacing: DSSpace.s4) {
                icon
                details
                Spacer(minLength: DSSpace.s2)
                chip
                configureButton
            }
            .frame(minWidth: DSDimension.Settings.inlineActionsMinWidth)

            HStack(alignment: .top, spacing: DSSpace.s4) {
                icon
                VStack(alignment: .leading, spacing: DSSpace.s3) {
                    details
                    HStack {
                        chip
                        Spacer()
                        configureButton
                    }
                }
            }
        }
        .padding(.horizontal, AppConstants.SettingsUI.cardPadding)
        .padding(.vertical, DSSpace.s4)
    }

    // MARK: - Brand icon helper

    /// Cached per-asset existence check. `NSImage(named:)` allocates and decodes. Caching the
    /// boolean lookup keeps row rendering free of asset-catalog work on every redraw.
    nonisolated(unsafe) private static var brandIconExistsCache: [String: Bool] = [:]
    /// Guards `brandIconExistsCache`; the static is shared by every instance.
    private static let brandIconCacheLock = NSLock()

    /// Returns whether an asset of the given name exists in the bundle's asset
    /// catalog, caching the result so the lookup happens at most once per asset.
    private static func brandIconExists(_ asset: String) -> Bool {
        brandIconCacheLock.lock()
        defer { brandIconCacheLock.unlock() }
        if let cached = brandIconExistsCache[asset] { return cached }
        let exists = NSImage(named: asset) != nil
        brandIconExistsCache[asset] = exists
        return exists
    }

    /// Returns a brand-asset icon if the named asset exists, falling back to
    /// a colored SF Symbol otherwise. Assets render as template images so they
    /// adopt the foreground style automatically.
    ///
    /// - Parameters:
    ///   - asset: Asset-catalog name to try first.
    ///   - fallback: SF Symbol used when the asset is missing.
    ///   - color: Tint applied to both the asset and the fallback.
    @ViewBuilder
    private func brandIcon(_ asset: String, fallback: String, color: Color) -> some View {
        Group {
            if Self.brandIconExists(asset) {
                Image(asset)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                    .foregroundStyle(color)
            } else {
                Image(systemName: fallback)
                    .font(.system(size: DSFont.Size.md, weight: .medium))
                    .foregroundStyle(color)
            }
        }
        .frame(width: Self.iconColumnWidth)
    }

    // MARK: - Masked inputs

    /// Twitch row status, with the channel masked for Streamer Mode.
    private var twitchStatus: Status {
        let channel = twitchChannel.map { StreamerMode.mask($0, style: .channel, isOn: streamerMode) }
        return Status.twitch(
            connected: twitchConnected,
            channel: channel,
            permissionPaused: permissionPaused,
            muted: twitchBotMuted
        )
    }

    /// Stream Widgets row status, with the link masked for Streamer Mode.
    private var widgetStatus: Status {
        let link = StreamerMode.mask(widgetURL, style: .url, isOn: streamerMode)
        return Status.widget(
            serverState: serverState,
            link: link,
            permissionPaused: permissionPaused,
            trackingEnabled: trackingEnabled,
            widgetServerFailed: widgetServerFailed
        )
    }
}

// MARK: - Status

extension IntegrationDashboardView {

    /// One row's chip and the line under the row name.
    ///
    /// Pure and `nonisolated` so every state is testable without rendering the
    /// view (same shape as `StreamDeckPaneStatus`). Each resolver reports the
    /// first thing in the user's way: missing Music permission, then the
    /// integration being off, then Sync Music being off (Discord and Stream
    /// Widgets only), then its connection state.
    nonisolated struct Status: Equatable {
        /// The row's chip: label, tint, and glyph.
        let chip: StatusChip.Descriptor
        /// Plain-language detail shown under the row name.
        let subtitle: String

        /// Every chip label any row can show. All three rows size to the
        /// widest, so the chips line up in a column and never resize.
        static let allLabels = [
            "Paused", "Connected", "Disconnected", "Off", "Muted",
            "Connecting", "Running", "Starting", "Couldn't start",
            // Discord failures, shared with the Discord pane's chip.
            "Discord not running", "Refused", "Can't reach", "Not configured"
        ]

        // MARK: - Resolvers

        /// Twitch chat row.
        ///
        /// - Parameters:
        ///   - connected: Whether the chat bot is connected.
        ///   - channel: Channel login, already masked for Streamer Mode.
        ///   - permissionPaused: Music Automation permission is denied.
        ///   - muted: The bot's Mute switch. Ranks below missing Music
        ///     permission, which stops paid playback too, so "paid requests
        ///     still work" would be wrong then.
        static func twitch(connected: Bool, channel: String?, permissionPaused: Bool, muted: Bool = false) -> Status {
            if permissionPaused { return paused("Will reply once Music permission is restored.") }
            if connected && muted { return off("Muted", "Connected; paid requests still work.") }
            guard connected else {
                // Not "sign in": a signed-in account can still be disconnected.
                return off("Disconnected", "Open Twitch settings to connect.")
            }
            let target = channel.map { "@\($0)" } ?? "your channel"
            return on("Connected", "Chat commands work in \(target).")
        }

        /// Discord profile row.
        ///
        /// "Off" outranks Sync Music being off: a streamer who switched Discord
        /// off is better served by that than by a Paused chip. A connecting or
        /// disconnected session takes its chip from
        /// `DiscordSettingsView.connectionChip`, so General and the Discord
        /// pane name the same state with the same word and tint.
        ///
        /// - Parameters:
        ///   - enabled: The "Show on Discord" switch.
        ///   - state: Discord IPC connection lifecycle.
        ///   - failure: Why the last connect attempt failed, if it did.
        ///   - permissionPaused: Music Automation permission is denied.
        ///   - trackingEnabled: The "Sync Music" setting. Off clears the song
        ///     from the profile, so a live connection reads as Paused.
        static func discord(
            enabled: Bool,
            state: DiscordRPCService.ConnectionState,
            failure: DiscordRPCService.ConnectionFailure = .none,
            permissionPaused: Bool,
            trackingEnabled: Bool = true
        ) -> Status {
            if permissionPaused { return paused("Paused while Music permission is missing.") }
            guard enabled else {
                return off("Off", "Turn it on to share Apple Music on your Discord profile.")
            }
            if !trackingEnabled { return paused("Paused while Sync Music is off.") }
            if state == .connected {
                return on("Connected", "Your profile shows the song while music plays.")
            }
            return Status(
                chip: DiscordSettingsView.connectionChip(presenceEnabled: true, state: state, failure: failure),
                subtitle: discordSubtitle(state: state, failure: failure)
            )
        }

        /// Detail line for a Discord session that isn't connected. Only a
        /// recorded `.notRunning` failure tells the user to open Discord; a
        /// refused, blocked, or unconfigured connection points at the Discord
        /// pane, which explains the fix.
        ///
        /// - Parameters:
        ///   - state: Discord IPC connection lifecycle (`.connecting` or
        ///     `.disconnected`).
        ///   - failure: Why the last connect attempt failed, if it did.
        private static func discordSubtitle(
            state: DiscordRPCService.ConnectionState,
            failure: DiscordRPCService.ConnectionFailure
        ) -> String {
            guard state == .disconnected else { return "Looking for the Discord app." }
            switch failure {
            case .none: return "Looking for the Discord app."
            case .notRunning: return "Open the Discord app and WolfWave connects on its own."
            case .handshakeRejected: return "Discord refused the connection. Open Discord settings to see why."
            case .socketUnavailable:
                return "Discord isn't answering. WolfWave keeps retrying. If this stays, restart Discord."
            case .notConfigured: return "This build can't connect to Discord. Open Discord settings for details."
            }
        }

        /// Stream Widgets row.
        ///
        /// A stopped server reads "Off" even while Sync Music is off, matching
        /// the Discord row: the integration being off outranks the pause. A
        /// server that couldn't start keeps its error, since turning Sync Music
        /// back on would not fix it. The same goes for a widget page that
        /// couldn't bind its port while the WebSocket server runs.
        ///
        /// - Parameters:
        ///   - serverState: Lifecycle of the widget server.
        ///   - link: Browser-source link, already masked for Streamer Mode.
        ///   - permissionPaused: Music Automation permission is denied.
        ///   - trackingEnabled: The "Sync Music" setting. Off clears the
        ///     widget, so a running or starting server reads as Paused.
        ///   - widgetServerFailed: The widget page server gave up binding its
        ///     port (`WebSocketServerService.widgetHTTPFailed`). Ignored while
        ///     the WebSocket server is stopped or itself failed.
        static func widget(
            serverState: WebSocketServerService.ServerState,
            link: String,
            permissionPaused: Bool,
            trackingEnabled: Bool = true,
            widgetServerFailed: Bool = false
        ) -> Status {
            if permissionPaused { return paused("Track updates are paused until Music permission is restored.") }
            switch serverState {
            case .stopped:
                return off("Off", "Turn on Stream Widgets to feed your overlay.")
            case .error:
                return couldNotStart("The widget server couldn't start. Open Stream Widgets to see why.")
            case _ where widgetServerFailed:
                return couldNotStart("The widget page couldn't start. Its port may be in use. Open Stream Widgets.")
            case _ where !trackingEnabled:
                return paused("Track updates are paused while Sync Music is off.")
            case .listening:
                // "Running", not "Ready for OBS": the server can't see whether
                // a browser source ever loaded the page.
                return on("Running", "Add this to OBS as a browser source: \(link)")
            case .starting:
                return starting("Starting", "Starting the widget server.")
            }
        }

        // MARK: - Private Helpers

        /// A green chip for a live connection or running server.
        private static func on(_ text: String, _ subtitle: String) -> Status {
            Status(
                chip: .init(text: text, color: DSColor.success, symbol: StatusChip.StateGlyph.on),
                subtitle: subtitle
            )
        }

        /// A neutral chip for an integration that is off or disconnected.
        private static func off(_ text: String, _ subtitle: String) -> Status {
            Status(
                chip: .init(text: text, color: DSColor.neutral, symbol: StatusChip.StateGlyph.off),
                subtitle: subtitle
            )
        }

        /// The red "Couldn't start" chip for a server that failed to come up.
        private static func couldNotStart(_ subtitle: String) -> Status {
            Status(
                chip: .init(text: "Couldn't start", color: DSColor.error, symbol: StatusChip.StateGlyph.error),
                subtitle: subtitle
            )
        }

        /// An amber chip for a connection or server that is still starting.
        private static func starting(_ text: String, _ subtitle: String) -> Status {
            Status(
                chip: .init(text: text, color: DSColor.warning, symbol: StatusChip.StateGlyph.starting),
                subtitle: subtitle
            )
        }

        /// The amber "Paused" chip: the integration works, but no song reaches it.
        private static func paused(_ subtitle: String) -> Status {
            Status(
                chip: .init(text: "Paused", color: DSColor.warning, symbol: StatusChip.StateGlyph.paused),
                subtitle: subtitle
            )
        }
    }
}

#Preview("Connected") {
    IntegrationDashboardView(
        twitchConnected: true,
        twitchChannel: "nightowlstream",
        discordEnabled: true,
        discordState: .connected,
        serverState: .listening,
        widgetURL: "http://localhost:8766"
    )
    .padding()
    .frame(width: 720)
    .background(Color(nsColor: .underPageBackgroundColor))
}

#Preview("Sync Music off") {
    IntegrationDashboardView(
        twitchConnected: true,
        twitchChannel: "nightowlstream",
        discordEnabled: true,
        discordState: .connected,
        serverState: .listening,
        widgetURL: "http://localhost:8766",
        trackingEnabled: false
    )
    .padding()
    .frame(width: 720)
    .background(Color(nsColor: .underPageBackgroundColor))
}

#Preview("Stacked (narrow)") {
    IntegrationDashboardView(
        twitchConnected: false,
        discordEnabled: true,
        discordState: .disconnected,
        serverState: .listening,
        widgetURL: "http://localhost:8766"
    )
    .padding()
    .frame(width: 380)
    .background(Color(nsColor: .underPageBackgroundColor))
}

#Preview("Off and failing") {
    IntegrationDashboardView(
        twitchConnected: false,
        discordEnabled: true,
        discordState: .connecting,
        serverState: .error,
        widgetURL: "http://localhost:8766"
    )
    .padding()
    .frame(width: 720)
    .background(Color(nsColor: .underPageBackgroundColor))
}
