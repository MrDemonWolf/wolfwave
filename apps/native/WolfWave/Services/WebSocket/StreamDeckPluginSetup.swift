//
//  StreamDeckPluginSetup.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-28.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit

/// Hands the bundled Stream Deck plugin, and the credential it needs, to
/// Elgato's Stream Deck app.
///
/// The plugin ships inside WolfWave so the two always speak the same protocol
/// version. Installing is Elgato's own flow: opening a `.streamDeckPlugin` file
/// makes the Stream Deck app ask the user to confirm. Connecting opens a
/// `streamdeck://` link that Elgato routes to the plugin, which saves the token
/// and port (`apps/streamdeck/src/deep-link.ts`).
enum StreamDeckPluginSetup {

    // MARK: - Nested Types

    /// Why an install or connect could not be handed over.
    enum SetupError: Error {
        /// The Stream Deck app is not on this Mac.
        case streamDeckMissing
        /// This build carries no plugin. Only possible in a local build made
        /// without Bun; release signing refuses a bundle without it.
        case pluginMissing
        /// The token or port cannot form a valid link.
        case invalidCredential
    }

    // MARK: - Constants

    /// Bundle identifier of Elgato's Stream Deck app.
    private static let streamDeckBundleIdentifier = "com.elgato.StreamDeck"
    /// The plugin's UUID. Must equal `UUID` in its `manifest.json`.
    nonisolated static let pluginUUID = "com.mrdemonwolf.wolfwave"

    // MARK: - Public Methods

    /// Where the Stream Deck app is installed, or `nil` when it isn't.
    static var streamDeckAppURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: streamDeckBundleIdentifier)
    }

    /// The plugin file inside this app, or `nil` when the build lacks it.
    static var bundledPluginURL: URL? {
        Bundle.main.url(forResource: "WolfWave", withExtension: "streamDeckPlugin")
    }

    /// Opens the bundled plugin in the Stream Deck app, which asks to install it.
    static func install() async throws {
        guard let plugin = bundledPluginURL else { throw SetupError.pluginMissing }
        try await open(plugin, activates: true)
    }

    /// Sends the control token and port to the installed plugin.
    ///
    /// Success means the link was handed over, not that the plugin connected.
    /// Watch `WebSocketServerService.controlConnectionCount` for that.
    static func connect(token: String, port: UInt16) async throws {
        guard let link = connectURL(token: token, port: port) else { throw SetupError.invalidCredential }
        try await open(link, activates: false)
    }

    /// The Connect link: `streamdeck://plugins/message/<UUID>/connect` with the
    /// token and port in the fragment.
    ///
    /// `streamdeck=hidden` keeps Stream Deck 7 and later in the background.
    /// Older versions ignore it and come forward. Never log this URL; it holds
    /// the control token.
    ///
    /// - Returns: `nil` for a malformed token or port 0.
    nonisolated static func connectURL(token: String, port: UInt16) -> URL? {
        guard WebSocketAuthToken.isValid(token), port > 0 else { return nil }
        return URL(
            string: "streamdeck://plugins/message/\(pluginUUID)/connect?streamdeck=hidden#token=\(token)&port=\(port)"
        )
    }

    // MARK: - Private Helpers

    /// Opens `url` with the Stream Deck app by location, never through the
    /// default handler: another app can claim the `streamdeck` scheme, and it
    /// would be handed the control token.
    private static func open(_ url: URL, activates: Bool) async throws {
        guard let app = streamDeckAppURL else { throw SetupError.streamDeckMissing }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
    }
}
