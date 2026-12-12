//
//  WebSocketServerCard.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-10-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

// MARK: - Server Card

/// Stream Widgets server switch, its reach summary, and the "Couldn't start"
/// callout. Rendered by ``WebSocketSettingsView``.
struct WebSocketServerCard: View {
    // MARK: - Properties

    /// The toggle's change notification animates unless Reduce Motion is on.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The shared server switch (overlay and Stream Deck both ride on it).
    @AppStorage(AppConstants.UserDefaults.websocketEnabled)
    private var websocketEnabled = false

    /// Hides the LAN address in the reach summary; it does not change reach.
    @AppStorage(AppConstants.UserDefaults.streamerModeEnabled)
    private var streamerMode = false

    /// Stored WebSocket port, used only for display here (edited in
    /// `WebSocketCustomOverlayCard`). Not re-clamped, so it shows the raw value.
    @AppStorage(AppConstants.UserDefaults.websocketServerPort)
    private var storedPort: Int = Int(AppConstants.WebSocketServer.defaultPort)

    /// Live server state, owned by the parent so the status chip and this card
    /// can never disagree about whether the server came up.
    let serverState: WebSocketServerService.ServerState
    /// Number of connected overlay clients.
    let clientCount: Int

    /// This Mac's LAN IPv4 address, or `nil` when there is none (the summary
    /// then says "this Mac" only).
    let localNetworkIP: String?

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: AppConstants.SettingsUI.cardRowSpacing) {
            // The hint states the reach of what the switch just turned on. The
            // server is bound on the LAN, not only on this Mac, and nothing in
            // the pane said so: a detail worth knowing before you put the
            // address in a browser source on a shared network.
            ToggleSettingRow(
                title: "Enable Stream Widgets",
                subtitle: "Show live song updates in your overlay.",
                isOn: $websocketEnabled,
                accessibilityIdentifier: "websocketEnabledToggle",
                status: serverStatus,
                statusLabels: Self.serverStatusLabels,
                onChange: { _ in
                    withMotionSafeAnimation(.easeInOut(duration: DSMotion.Duration.base), reduceMotion: reduceMotion) {
                        notifyServerSettingChanged()
                    }
                },
                hint: serverReachSummary,
                hintSystemImage: "network"
            )

            // The switch is on but the listener is not: usually the port is
            // taken. Say so here, next to the switch, instead of leaving a
            // green-looking toggle over a dead overlay. The port to change is
            // in the last card, so the copy names it and the button goes there;
            // the Widget Setup port above belongs to a different server.
            if websocketEnabled && serverState == .error {
                CalloutBanner(
                    "Port \(storedPort) may be in use. Turn this off, change Port under"
                        + " Build your own overlay below, then turn it back on.",
                    title: "Couldn't start",
                    style: .error,
                    systemImage: "exclamationmark.octagon"
                ) {
                    Button("Go to Port", action: goToPort)
                        .buttonStyle(.bordered)
                        .pointerCursor()
                        .accessibilityIdentifier("websocketGoToPortButton")
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // MARK: - Private Helpers

    /// Every label `serverStatus` can return, so the chip keeps one width.
    /// "88 connected" stands in for any two-digit client count.
    private static let serverStatusLabels = ["Listening", "88 connected", "Starting", "Couldn't start", "Stopped"]

    /// Server chip for `serverState`. A listening server shows how many
    /// overlays are connected once one joins.
    private var serverStatus: StatusChip.Descriptor {
        switch serverState {
        case .listening:
            return .init(
                text: clientCount > 0 ? "\(clientCount) connected" : "Listening",
                color: DSColor.success,
                symbol: StatusChip.StateGlyph.on
            )
        case .starting:
            return .init(text: "Starting", color: DSColor.warning, symbol: StatusChip.StateGlyph.starting)
        case .error:
            return .init(text: "Couldn't start", color: DSColor.error, symbol: StatusChip.StateGlyph.error)
        case .stopped:
            return .init(text: "Stopped", color: DSColor.neutral, symbol: StatusChip.StateGlyph.off)
        }
    }

    /// One sentence describing where the server can be reached right now.
    ///
    /// Streamer Mode masks the address, it does not change the reach. An earlier
    /// version returned "Serving on this Mac" whenever masking was on, which told
    /// the user the server was local-only while it was still bound on the LAN.
    /// Masking a value must never restate the fact it is hiding.
    private var serverReachSummary: String {
        guard websocketEnabled else {
            return "Nothing is served while this is off. Your song data stays on this Mac."
        }
        guard let ip = localNetworkIP else {
            return "Serving on this Mac at port \(storedPort)."
        }
        guard !streamerMode else {
            return "Serving on this Mac and on your local network, port \(storedPort)."
        }
        return "Serving on this Mac and to \(ip) on your local network, port \(storedPort)."
    }

    /// Scrolls the pane to Build your own overlay, which holds this server's
    /// Port field, and flashes it, through the shared deep-link path.
    private func goToPort() {
        SettingsNavigation.shared.pending = SettingsDeepLink(pane: .websocket, section: "custom-overlay")
    }

    /// Posts a `websocketServerChanged` notification without altering settings.
    /// Used after a setting change persists, to nudge the service to re-read.
    private func notifyServerSettingChanged() {
        NotificationCenter.default.postWebSocketServerChanged()
    }
}
