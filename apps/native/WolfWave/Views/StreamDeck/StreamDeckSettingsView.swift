//
//  StreamDeckSettingsView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-08-17.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// Stream Deck control: the capability switch, the credential, and how to set up
/// the plugin.
///
/// Split out of Stream Widgets, which had both credentials one divider apart in
/// a single card. They share a server and a port but not a threat model: the
/// overlay token is read-only and reachable across the LAN, while this one runs
/// commands and is refused from anything but literal loopback. Rendering them as
/// siblings said, through proximity alone, that they were interchangeable.
struct StreamDeckSettingsView: View {

    /// Sends the user to Stream Widgets, which owns the shared server switch.
    let openStreamWidgets: () -> Void

    // MARK: - Properties

    /// The Stream Deck command capability. Defaults to **on** (see
    /// `Defaults.streamDeckControlEnabled`); commands are still gated by the
    /// control token and loopback-only transport.
    @AppStorage(AppConstants.UserDefaults.streamDeckControlEnabled)
    private var controlEnabled = AppConstants.UserDefaults.Defaults.streamDeckControlEnabled

    /// The shared WebSocket server switch, owned by the Stream Widgets pane.
    /// Read here to explain why keys would do nothing while it is off.
    @AppStorage(AppConstants.UserDefaults.websocketEnabled)
    private var websocketEnabled = false

    /// Masks the control token on camera.
    @AppStorage(AppConstants.UserDefaults.streamerModeEnabled)
    private var streamerMode = false

    /// The shared server's stored port, edited in Stream Widgets. Read here so
    /// Connect sends the port the plugin has to use.
    @AppStorage(AppConstants.UserDefaults.websocketServerPort)
    private var storedWebSocketPort: Int = Int(AppConstants.WebSocketServer.defaultPort)

    /// The control credential (`wolfwave.control.<hex>`). Empty until the
    /// first `.task` loads or creates it off the main actor (Keychain I/O);
    /// the editor writes rotations back through this binding.
    @State private var currentControlToken: String = ""

    /// Keeps the token editor from showing an empty value while Keychain loads.
    @State private var isLoadingTokens = true

    /// The overlay credential, read but never shown here. The editor needs it to
    /// reject a control token that collides with it.
    @State private var currentOverlayToken: String = ""

    /// Collapses the server-state chip animation under Reduce Motion.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Live state of the shared server, seeded from the running service so the
    /// first frame already reflects reality, then kept current by
    /// `.websocketServerStateChanged`. The chip reads Ready only for `.listening`.
    @State private var serverState: WebSocketServerService.ServerState =
        AppDelegate.shared?.websocketServer?.state ?? .stopped

    /// Connected Stream Deck plugins, read from the service whenever it posts a
    /// state change.
    @State private var controlConnections = AppDelegate.shared?.websocketServer?.controlConnectionCount ?? 0

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: AppConstants.SettingsUI.sectionSpacing) {
            Text("Control WolfWave from your Stream Deck.")
                .fieldSubtitle()

            controlCard
                .deepLinkSection("control")
            setupCard
                .deepLinkSection("setup")
            tokenCard
                .deepLinkSection("token")
        }
        .task {
            guard currentControlToken.isEmpty || currentOverlayToken.isEmpty else { return }
            let tokens = await Task.detached(priority: .userInitiated) {
                (
                    WebSocketAuthToken.currentOrCreate(for: .control),
                    WebSocketAuthToken.currentOrCreate(for: .overlay)
                )
            }.value
            currentControlToken = tokens.0
            currentOverlayToken = tokens.1
            isLoadingTokens = false
        }
        .task(id: websocketEnabled) {
            // Re-seed when the switch flips: the notification may have fired
            // while this pane was not on screen.
            serverState = AppDelegate.shared?.websocketServer?.state ?? .stopped
            controlConnections = AppDelegate.shared?.websocketServer?.controlConnectionCount ?? 0
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: Notification.Name.websocketServerStateChanged
            )
        ) { notification in
            guard let rawValue = notification.stateString,
                  let state = WebSocketServerService.ServerState(rawValue: rawValue) else { return }
            withMotionSafeAnimation(.easeInOut(duration: DSMotion.Duration.base), reduceMotion: reduceMotion) {
                serverState = state
                controlConnections = AppDelegate.shared?.websocketServer?.controlConnectionCount ?? 0
            }
        }
    }

    // MARK: - Status

    /// Reports the first thing standing between the user and a working key, so
    /// the chip is never a bare "Off" that leaves them hunting for which switch.
    /// Resolution lives in ``StreamDeckPaneStatus`` so the precedence rule is
    /// testable without the view.
    private var status: StreamDeckPaneStatus.Resolved {
        StreamDeckPaneStatus.resolve(
            controlEnabled: controlEnabled,
            serverEnabled: websocketEnabled,
            serverState: serverState
        )
    }

    // MARK: - Control Card

    /// The command switch with its loopback-only footnote, and a callout when
    /// the shared server is off or failed to start. The callout carries its own
    /// jump to Stream Widgets, where the fix lives.
    ///
    /// One padded card, one rhythm: the footnote belongs to the switch (the row
    /// draws it), and the callout sits one row gap below with its button inside.
    private var controlCard: some View {
        VStack(alignment: .leading, spacing: AppConstants.SettingsUI.cardRowSpacing) {
            ToggleSettingRow(
                title: "Allow Stream Deck commands",
                subtitle: "Let a Stream Deck key skip songs, hold the queue, and toggle your overlay.",
                isOn: $controlEnabled,
                accessibilityIdentifier: "streamDeckControlEnabledToggle",
                status: status,
                statusLabels: StreamDeckPaneStatus.allLabels,
                hint: "Commands are only accepted from this Mac. A Stream Deck on another"
                    + " machine, or anything on your network, is refused.",
                hintSystemImage: "lock.fill"
            )

            // The coupling, stated rather than hidden. Both panes are served by
            // one WebSocketServerService on one port, so turning this on while
            // the server is off does nothing, and a key would just sit there
            // looking broken.
            if !websocketEnabled {
                CalloutBanner(
                    "Stream Deck and your overlay share one connection, and it's currently off."
                        + " Turn on Stream Widgets and your keys start working.",
                    title: "The connection is off",
                    style: .warning,
                    systemImage: "bolt.horizontal.circle"
                ) {
                    // Bordered like the error callout's button: the banner's
                    // orange stays a state color, never a filled action.
                    Button("Open Stream Widgets", action: openStreamWidgets)
                        .buttonStyle(.bordered)
                        .pointerCursor()
                        .accessibilityIdentifier("streamDeckOpenStreamWidgetsButton")
                }
            } else if serverState == .error {
                // Switch on, server dead: a key would do nothing, so say why and
                // where the fix lives. The button lands on the Port field in
                // Build your own overlay, not the top of Stream Widgets.
                CalloutBanner(
                    "Port may be in use. Open Stream Widgets, turn it off,"
                        + " and change Port under Build your own overlay.",
                    title: "Couldn't start",
                    style: .error,
                    systemImage: "exclamationmark.octagon"
                ) {
                    Button("Open Stream Widgets", action: openCustomOverlayPort)
                        .buttonStyle(.bordered)
                        .pointerCursor()
                        .accessibilityIdentifier("streamDeckServerErrorOpenStreamWidgetsButton")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    /// Opens Stream Widgets scrolled to Build your own overlay, the card that
    /// holds the shared server's Port field, through the same deep-link path
    /// the menu bar and docs links use.
    private func openCustomOverlayPort() {
        SettingsNavigation.shared.pending = SettingsDeepLink(pane: .websocket, section: "custom-overlay")
    }

    // MARK: - Token Card

    /// The control-token editor, and nothing above it: the row's title, its
    /// one line, the field with Reveal and Copy, then Regenerate. Same shape as
    /// the Overlay Token row in Stream Widgets, which renders the same editor.
    ///
    /// The card used to stack an eyebrow, a paragraph, the field title, and a
    /// caption before the field: four levels of text for one value. The one
    /// line keeps the two things that matter: it's a password, and it isn't
    /// the overlay token. Connect sends it for you; this card is for pasting it
    /// by hand or replacing it.
    ///
    /// `otherToken` hands the editor the overlay token so a pasted value that
    /// matches the overlay credential is refused.
    private var tokenCard: some View {
        ZStack {
            WebSocketTokenEditorRow(
                role: .control,
                title: "Stream Deck Control Token",
                subtitle: "A password for the Stream Deck plugin. Connect sends it for you. Not your overlay token.",
                currentToken: $currentControlToken,
                streamerMode: streamerMode,
                otherToken: currentOverlayToken
            )
            .skeleton(isLoadingTokens)

            if isLoadingTokens {
                LoadingRow(text: "Loading Stream Deck credentials…")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyleUnpadded()
    }

    // MARK: - Setup Card

    /// Install, connect, add a key.
    private var setupCard: some View {
        StreamDeckSetupCard(
            controlToken: currentControlToken,
            port: resolvedWebSocketPort,
            isServerListening: websocketEnabled && serverState == .listening,
            controlConnections: controlConnections
        )
    }

    /// The port the shared server binds, resolved the same way the service
    /// resolves it, so Connect sends the port the plugin must dial.
    private var resolvedWebSocketPort: UInt16 {
        Preferences.resolvePort(storedWebSocketPort, default: AppConstants.WebSocketServer.defaultPort)
    }
}
