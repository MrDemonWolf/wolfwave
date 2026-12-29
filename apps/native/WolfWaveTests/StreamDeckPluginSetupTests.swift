//
//  StreamDeckPluginSetupTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-28.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation
import Testing

@testable import WolfWave

/// Pins the Connect link the plugin parses and the rules behind the setup steps.
/// Never opens anything: that would launch the Stream Deck app on the test Mac.
@Suite("Stream Deck Plugin Setup")
struct StreamDeckPluginSetupTests {

    private static let token = String(repeating: "a1", count: 32)

    // MARK: - Connect link

    /// `apps/streamdeck/src/deep-link.ts` reads exactly this shape.
    @Test("The link carries the token and port in the fragment")
    func connectLinkShape() throws {
        let url = try #require(StreamDeckPluginSetup.connectURL(token: Self.token, port: 8765))

        #expect(url.scheme == "streamdeck")
        #expect(url.host() == "plugins")
        #expect(url.path() == "/message/com.mrdemonwolf.wolfwave/connect")
        #expect(url.query() == "streamdeck=hidden")
        #expect(url.fragment() == "token=\(Self.token)&port=8765")
    }

    @Test("A malformed token or port makes no link")
    func connectLinkRejectsBadInput() {
        #expect(StreamDeckPluginSetup.connectURL(token: "", port: 8765) == nil)
        #expect(StreamDeckPluginSetup.connectURL(token: String(Self.token.dropLast()), port: 8765) == nil)
        #expect(StreamDeckPluginSetup.connectURL(token: String(repeating: "&", count: 64), port: 8765) == nil)
        #expect(StreamDeckPluginSetup.connectURL(token: Self.token, port: 0) == nil)
    }

    // MARK: - Steps

    @Test("Install needs the Stream Deck app first, then a bundled plugin")
    func installPrecedence() {
        #expect(StreamDeckSetupStatus.install(hasStreamDeckApp: false, hasBundledPlugin: true) == .needsStreamDeckApp)
        #expect(StreamDeckSetupStatus.install(hasStreamDeckApp: false, hasBundledPlugin: false) == .needsStreamDeckApp)
        #expect(StreamDeckSetupStatus.install(hasStreamDeckApp: true, hasBundledPlugin: false) == .needsManualBuild)
        #expect(StreamDeckSetupStatus.install(hasStreamDeckApp: true, hasBundledPlugin: true) == .available)
    }

    @Test("Connect follows the app, the server, then the last press")
    func connectPrecedence() {
        func resolve(
            app: Bool = true, listening: Bool = true, connections: Int = 0,
            attempt: StreamDeckSetupStatus.Attempt = .none
        ) -> StreamDeckSetupStatus.Connect {
            StreamDeckSetupStatus.connect(
                hasStreamDeckApp: app, isServerListening: listening,
                controlConnections: connections, attempt: attempt)
        }

        #expect(resolve(app: false) == .needsStreamDeckApp)
        #expect(resolve(listening: false) == .serverNotReady)
        #expect(resolve(listening: false, attempt: .waiting) == .serverNotReady)
        #expect(resolve() == .available)
        #expect(resolve(attempt: .waiting) == .waiting)
        #expect(resolve(attempt: .noAnswer) == .noAnswer)
    }

    @Test("A live connection wins, but never over a stopped server")
    func connectedWins() {
        #expect(StreamDeckSetupStatus.connect(
            hasStreamDeckApp: true, isServerListening: true, controlConnections: 1, attempt: .noAnswer) == .connected)
        #expect(StreamDeckSetupStatus.connect(
            hasStreamDeckApp: true, isServerListening: false, controlConnections: 1, attempt: .none) == .serverNotReady)
    }
}
