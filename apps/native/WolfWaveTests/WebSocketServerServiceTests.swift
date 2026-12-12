//
//  WebSocketServerServiceTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-02-20.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import XCTest
import Network
@testable import WolfWave

/// Unit tests for WebSocket server state and admission policies. Network-bound
/// lifecycle and frame delivery stay in `WebSocketServerIntegrationTests`.
@MainActor
final class WebSocketServerServiceTests: XCTestCase {

    func testKeepaliveOptionsSet() throws {
        let parameters = WebSocketServerService.makeTCPParameters()
        let options = try XCTUnwrap(parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options)
        XCTAssertTrue(options.enableKeepalive)
        XCTAssertEqual(options.keepaliveIdle, 30)
        XCTAssertEqual(options.keepaliveInterval, 10)
        XCTAssertEqual(options.keepaliveCount, 3)
    }

    func testCommandWithoutHandlerAcksUnavailable() async {
        let service = WebSocketServerService()
        let command = StreamDeckCommand(action: .playPause, args: [:])
        let ack = await service.executeCommand(command)
        XCTAssertEqual(ack, .failure(command.action.rawValue, "unavailable"))
    }

    func testServiceInitializesWithDefaultPort() {
        let service = WebSocketServerService()
        XCTAssertEqual(service.state, .stopped)
        XCTAssertEqual(service.connectionCount, 0)
    }

    func testProgressTimerPolicySkipsZeroDurationWithConnectedClient() {
        XCTAssertFalse(WebSocketServerService.shouldRunProgressTimer(
            isEnabled: true,
            isOverlayVisible: true,
            isPlaying: true,
            duration: 0,
            connectionCount: 1,
            controlCount: 0
        ))
        XCTAssertTrue(WebSocketServerService.shouldRunProgressTimer(
            isEnabled: true,
            isOverlayVisible: true,
            isPlaying: true,
            duration: 180,
            connectionCount: 1,
            controlCount: 0
        ))
    }

    func testProgressTimerPolicyKeepsControlClientsLiveWhenOverlayHidden() {
        XCTAssertTrue(WebSocketServerService.shouldRunProgressTimer(
            isEnabled: true, isOverlayVisible: false, isPlaying: true,
            duration: 180, connectionCount: 1, controlCount: 1
        ))
        XCTAssertFalse(WebSocketServerService.shouldRunProgressTimer(
            isEnabled: true, isOverlayVisible: false, isPlaying: true,
            duration: 180, connectionCount: 1, controlCount: 0
        ))
        XCTAssertFalse(WebSocketServerService.shouldRunProgressTimer(
            isEnabled: true, isOverlayVisible: false, isPlaying: false,
            duration: 180, connectionCount: 0, controlCount: 1
        ))
    }

    func testInboundMessageLimitIsExplicitAndSmall() {
        XCTAssertGreaterThan(WebSocketServerService.maximumInboundMessageSize, 0)
        XCTAssertLessThanOrEqual(
            WebSocketServerService.maximumInboundMessageSize,
            64 * 1024
        )
    }

    /// `shouldAcceptNewConnection` truth table: refuses at the pending and total caps (and a
    /// negative count), applies tighter pending and total limits to remote peers (including
    /// per-peer pending), and never applies the remote limits to loopback.
    func testConnectionAdmissionCapsPendingAndTotalPeers() {
        XCTAssertTrue(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: 0,
            pendingCount: 0
        ))
        XCTAssertFalse(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: 0,
            pendingCount: WebSocketServerService.maximumPendingConnectionCount
        ))
        XCTAssertFalse(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: WebSocketServerService.maximumConnectionCount,
            pendingCount: 0
        ))
        XCTAssertTrue(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: WebSocketServerService.maximumConnectionCount - 1,
            pendingCount: 0
        ))
        XCTAssertFalse(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: WebSocketServerService.maximumConnectionCount - 1,
            pendingCount: 1
        ))
        XCTAssertFalse(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: -1,
            pendingCount: 0
        ))
        XCTAssertFalse(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: 0,
            pendingCount: WebSocketServerService.maximumRemotePendingConnectionCount,
            isLoopback: false
        ))
        XCTAssertTrue(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: 0,
            pendingCount: 0,
            isLoopback: false,
            peerPendingCount: 0
        ))
        XCTAssertTrue(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: 0,
            pendingCount: WebSocketServerService.maximumRemotePendingConnectionCount,
            isLoopback: true
        ))
        XCTAssertFalse(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: 0,
            pendingCount: 1,
            isLoopback: false,
            peerPendingCount: WebSocketServerService.maximumPendingConnectionsPerRemotePeer
        ))
        XCTAssertFalse(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: WebSocketServerService.maximumRemoteConnectionCount,
            pendingCount: 0,
            isLoopback: false,
            remoteActiveCount: WebSocketServerService.maximumRemoteConnectionCount
        ))
        XCTAssertTrue(WebSocketServerService.shouldAcceptNewConnection(
            activeCount: WebSocketServerService.maximumRemoteConnectionCount,
            pendingCount: 0,
            isLoopback: true,
            remoteActiveCount: WebSocketServerService.maximumRemoteConnectionCount
        ))
    }

    // MARK: - State Policy Tests

    func testProgressTimerDoesNotRunWithoutConnectedClients() async {
        let service = WebSocketServerService(port: 0)

        await service.updateNowPlaying(
            track: "Quiet Track",
            artist: "Test Artist",
            album: "Test Album",
            duration: 180,
            elapsed: 10
        )

        let active = await service.isProgressTimerActive
        XCTAssertFalse(active, "Playback state caching must not create an idle one-second task")
    }

    func testOverlayVisibilityToggleUpdatesHealthSnapshot() async {
        let service = WebSocketServerService(port: 0)
        XCTAssertTrue(service.overlayVisible)

        let hidden = await service.toggleOverlayVisibility()
        XCTAssertFalse(hidden)
        XCTAssertFalse(service.overlayVisible)

        let shown = await service.toggleOverlayVisibility()
        XCTAssertTrue(shown)
        XCTAssertTrue(service.overlayVisible)
    }

    /// A new track clears the previous artwork. A late artwork result for the old track is
    /// ignored, the current track's is accepted, and an identical repeat is a no-op (returns
    /// false).
    func testArtworkResultIsScopedToCurrentTrackIdentity() async {
        let service = WebSocketServerService(port: 0)

        await service.updateNowPlaying(
            track: "Track A",
            artist: "Artist A",
            album: "Album A",
            duration: 180,
            elapsed: 10,
            artworkURL: "https://example.com/a.jpg"
        )
        await service.updateNowPlaying(
            track: "Track B",
            artist: "Artist B",
            album: "Album B",
            duration: 200,
            elapsed: 0,
            artworkURL: nil
        )

        let cleared = await service.artworkState
        XCTAssertNil(cleared.url, "A new track must not inherit the previous track artwork")

        let acceptedOld = await service.updateArtworkURL(
            "https://example.com/late-a.jpg",
            track: "Track A",
            artist: "Artist A"
        )
        XCTAssertFalse(acceptedOld, "An out-of-order artwork result must be ignored")

        let acceptedCurrent = await service.updateArtworkURL(
            "https://example.com/b.jpg",
            track: "Track B",
            artist: "Artist B"
        )
        XCTAssertTrue(acceptedCurrent)
        let current = await service.artworkState
        XCTAssertEqual(current.url, "https://example.com/b.jpg")

        let acceptedDuplicate = await service.updateArtworkURL(
            "https://example.com/b.jpg",
            track: "Track B",
            artist: "Artist B"
        )
        XCTAssertFalse(acceptedDuplicate, "An identical artwork result must be a no-op")
    }

    // MARK: - Widget HTTP Lifecycle

    /// Two distinct free ports from the kernel. Both throwaway widget servers
    /// stay bound until both ports are read, so the kernel can't hand back the
    /// same port twice, then both are stopped.
    private func twoFreeWidgetPorts() async throws -> (UInt16, UInt16) {
        let first = WidgetHTTPService(port: 0)
        let second = WidgetHTTPService(port: 0)
        defer {
            first.stop()
            second.stop()
        }
        first.start()
        second.start()
        try await first.ready()
        try await second.ready()
        return (try XCTUnwrap(first.boundPort), try XCTUnwrap(second.boundPort))
    }

    /// The widget HTTP server follows the WebSocket listener, not `.listening`.
    /// `startServer` enables it in the same actor turn that creates the
    /// listener, so it is already up while the listener is still `.starting`.
    /// Starting again (server or widget) reuses it, a port change while running
    /// rebinds, stopping takes it down, and a port change while stopped leaves
    /// it down. Ports come from the kernel, so nothing machine-global is bound.
    func testWidgetHTTPFollowsListenerLifecycle() async throws {
        let store = DefaultsStore.store
        let keys = AppConstants.UserDefaults.self
        let savedPort = store.object(forKey: keys.widgetPort)
        let savedEnabled = store.object(forKey: keys.widgetHTTPEnabled)
        defer {
            store.set(savedPort, forKey: keys.widgetPort)
            store.set(savedEnabled, forKey: keys.widgetHTTPEnabled)
        }
        let (widgetPort, movedPort) = try await twoFreeWidgetPorts()
        store.set(Int(widgetPort), forKey: keys.widgetPort)
        store.set(true, forKey: keys.widgetHTTPEnabled)
        let service = WebSocketServerService(port: 0)

        // No listener yet: the widget server waits for the next server start.
        await service.setWidgetHTTPEnabled(true)
        let beforeStart = await service.widgetHTTPPort
        XCTAssertNil(beforeStart)

        await service.setEnabled(true)
        let started = await service.widgetHTTPPort
        XCTAssertEqual(started, widgetPort, "startServer must bring the widget server up with the listener")
        let original = await service.widgetHTTP
        XCTAssertNotNil(original)

        // Starting while already started is a no-op for both servers.
        await service.setEnabled(true)
        await service.setWidgetHTTPEnabled(true)
        let afterRestart = await service.widgetHTTP
        XCTAssertTrue(afterRestart === original, "a second start must not replace the running widget server")

        await service.updateWidgetPort(movedPort)
        let moved = await service.widgetHTTPPort
        let rebound = await service.widgetHTTP
        XCTAssertEqual(moved, movedPort)
        XCTAssertNotNil(rebound)
        XCTAssertFalse(rebound === original, "a port change must rebind the widget server")

        await service.setEnabled(false)
        let stoppedPort = await service.widgetHTTPPort
        let stoppedServer = await service.widgetHTTP
        XCTAssertNil(stoppedPort)
        XCTAssertNil(stoppedServer)

        await service.updateWidgetPort(widgetPort)
        let stillStopped = await service.widgetHTTPPort
        XCTAssertNil(stillStopped, "a port change while stopped must not start the widget server")
    }

    /// A widget page whose bind keeps failing (another app, or the WebSocket
    /// listener itself, holds the port) used to leave no trace: the WebSocket
    /// listener stayed `.listening`, so Settings and the General dashboard
    /// said "Running" while OBS got no page. The failure must reach
    /// `widgetHTTPFailed`, and stopping the page or the server must clear it.
    /// The factory forces `EADDRINUSE` and a 0.01 s backoff, so no real port
    /// is contended and the ~31 s production retry window shrinks to ~0.3 s.
    func testWidgetBindFailureIsReportedWhileWebSocketListens() async throws {
        try await SharedTestStateIsolation.withIsolatedSharedState {
            let store = DefaultsStore.store
            let (widgetPort, _) = try await twoFreeWidgetPorts()
            store.set(Int(widgetPort), forKey: AppConstants.UserDefaults.widgetPort)
            store.set(true, forKey: AppConstants.UserDefaults.widgetHTTPEnabled)

            let portInUse = ThreadSafeBox(true)
            let service = WebSocketServerService(port: 0)
            await service.setWidgetHTTPFactory { port, token in
                WidgetHTTPService(port: port, overlayToken: token, retryBaseDelay: 0.01) { parameters, nwPort in
                    if portInUse.value { throw NWError.posix(.EADDRINUSE) }
                    return try NWListener(using: parameters, on: nwPort)
                }
            }

            await service.setEnabled(true)
            let listening = await waitUntil { service.state == .listening }
            XCTAssertTrue(listening, "the WebSocket listener must come up on its own port")
            let reported = await waitUntil(timeout: .seconds(5)) { service.widgetHTTPFailed }
            XCTAssertTrue(reported, "a widget bind that never succeeds must be reported")
            XCTAssertEqual(service.state, .listening, "the WebSocket listener itself is fine")

            // Turning the page off clears the failure; a bind that succeeds keeps it clear.
            portInUse.set(false)
            await service.setWidgetHTTPEnabled(false)
            XCTAssertFalse(service.widgetHTTPFailed, "turning the widget page off must clear the failure")
            await service.setWidgetHTTPEnabled(true)
            let widget = await service.widgetHTTP
            try await XCTUnwrap(widget).ready()
            XCTAssertFalse(service.widgetHTTPFailed, "a widget page that bound must not read as failed")

            // A failure reported again is cleared by stopping the whole server.
            portInUse.set(true)
            await service.setWidgetHTTPEnabled(false)
            await service.setWidgetHTTPEnabled(true)
            let reportedAgain = await waitUntil(timeout: .seconds(5)) { service.widgetHTTPFailed }
            XCTAssertTrue(reportedAgain)
            await service.setEnabled(false)
            XCTAssertFalse(service.widgetHTTPFailed, "stopping the server must clear the widget failure")
        }
    }

}
