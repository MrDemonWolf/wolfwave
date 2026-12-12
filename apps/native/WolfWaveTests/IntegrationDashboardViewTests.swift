//
//  IntegrationDashboardViewTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-11-16.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation
import Testing
@testable import WolfWave

/// The General dashboard reports connections, not what an audience can see.
/// These pin the precedence (Music permission, then the switch, then Sync
/// Music, then the connection) and keep the copy from claiming more than
/// WolfWave knows.
@Suite("Integration dashboard status")
struct IntegrationDashboardViewTests {
    private typealias Status = IntegrationDashboardView.Status

    // MARK: - Twitch

    @Test("Twitch names the channel when connected and never says sign in when not")
    func twitch() {
        let connected = Status.twitch(connected: true, channel: "nightowlstream", permissionPaused: false)
        #expect(connected.chip.text == "Connected")
        #expect(connected.subtitle.contains("@nightowlstream"))

        let muted = Status.twitch(connected: true, channel: "nightowlstream", permissionPaused: false, muted: true)
        #expect(muted.chip.text == "Muted")
        let mutedDisconnected = Status.twitch(connected: false, channel: nil, permissionPaused: false, muted: true)
        #expect(mutedDisconnected.chip.text == "Disconnected")

        let noChannel = Status.twitch(connected: true, channel: nil, permissionPaused: false)
        #expect(noChannel.subtitle.contains("your channel"))

        let disconnected = Status.twitch(connected: false, channel: "nightowlstream", permissionPaused: false)
        #expect(disconnected.chip.text == "Disconnected")
        #expect(!disconnected.subtitle.localizedCaseInsensitiveContains("sign in"))
    }

    // MARK: - Discord

    @Test("Discord: the switch outranks the connection state")
    func discordSwitchOff() {
        for state in [DiscordRPCService.ConnectionState.connected, .connecting, .disconnected] {
            #expect(Status.discord(enabled: false, state: state, permissionPaused: false).chip.text == "Off")
        }
    }

    @Test(
        "Discord: each connection state has its own chip",
        arguments: [
            (DiscordRPCService.ConnectionState.connected, "Connected"),
            (.connecting, "Connecting"),
            // No failure recorded yet: still trying, the same word the Discord pane uses.
            (.disconnected, "Connecting")
        ]
    )
    func discordStates(state: DiscordRPCService.ConnectionState, text: String) {
        #expect(Status.discord(enabled: true, state: state, permissionPaused: false).chip.text == text)
    }

    @Test(
        "Discord: a recorded failure reads the same as the Discord pane's chip",
        arguments: [
            DiscordRPCService.ConnectionFailure.none, .notRunning, .handshakeRejected, .socketUnavailable,
            .notConfigured
        ]
    )
    func discordFailureMatchesDiscordPane(failure: DiscordRPCService.ConnectionFailure) {
        let row = Status.discord(enabled: true, state: .disconnected, failure: failure, permissionPaused: false)
        let pane = DiscordSettingsView.connectionChip(presenceEnabled: true, state: .disconnected, failure: failure)
        #expect(row.chip == pane)
    }

    @Test("Discord: only a not-running failure tells the user to open Discord")
    func discordSubtitleOnlyBlamesDiscordWhenNotRunning() {
        let failures: [DiscordRPCService.ConnectionFailure] = [
            .none, .handshakeRejected, .socketUnavailable, .notConfigured
        ]
        for failure in failures {
            let row = Status.discord(enabled: true, state: .disconnected, failure: failure, permissionPaused: false)
            #expect(!row.subtitle.contains("Open the Discord app"), "\(failure)")
        }
        let notRunning = Status.discord(enabled: true, state: .disconnected, failure: .notRunning, permissionPaused: false)
        #expect(notRunning.subtitle.contains("Open the Discord app"))
    }

    // MARK: - Stream Widgets

    @Test(
        "Stream Widgets: each server state has its own chip",
        arguments: [
            (WebSocketServerService.ServerState.listening, "Running"),
            (.starting, "Starting"),
            (.error, "Couldn't start"),
            (.stopped, "Off")
        ]
    )
    func widgetStates(state: WebSocketServerService.ServerState, text: String) {
        let status = Status.widget(serverState: state, link: "http://localhost:8766", permissionPaused: false)
        #expect(status.chip.text == text)
    }

    @Test("Stream Widgets: the link shows only while the server is listening")
    func widgetLink() {
        let link = "http://localhost:8766"
        #expect(Status.widget(serverState: .listening, link: link, permissionPaused: false).subtitle.contains(link))
        for state in [WebSocketServerService.ServerState.starting, .error, .stopped] {
            #expect(!Status.widget(serverState: state, link: link, permissionPaused: false).subtitle.contains(link))
        }
    }

    @Test(
        "Stream Widgets: a widget page that couldn't bind its port outranks a running server",
        arguments: [WebSocketServerService.ServerState.listening, .starting]
    )
    func widgetPageFailureOutranksRunning(state: WebSocketServerService.ServerState) {
        let link = "http://localhost:8766"
        let failed = Status.widget(serverState: state, link: link, permissionPaused: false, widgetServerFailed: true)
        #expect(failed.chip.text == "Couldn't start")
        #expect(failed.chip.color == DSColor.error)
        #expect(failed.chip.symbol == StatusChip.StateGlyph.error)
        #expect(failed.subtitle.contains("widget page"))
        // A page that isn't served must not invite adding the source.
        #expect(!failed.subtitle.contains(link))
        // Sync Music being off would not fix it, so the failure still shows.
        let syncOff = Status.widget(
            serverState: state, link: link, permissionPaused: false, trackingEnabled: false, widgetServerFailed: true)
        #expect(syncOff.chip.text == "Couldn't start")
    }

    @Test("Stream Widgets: the widget page flag changes nothing unless it is set, or the server is off or failed")
    func widgetPageFailureFlagIsScoped() {
        let link = "http://localhost:8766"
        #expect(Status.widget(serverState: .listening, link: link, permissionPaused: false, widgetServerFailed: false)
            .chip.text == "Running")
        #expect(Status.widget(serverState: .stopped, link: link, permissionPaused: false, widgetServerFailed: true)
            .chip.text == "Off")
        let wsError = Status.widget(serverState: .error, link: link, permissionPaused: false, widgetServerFailed: true)
        #expect(wsError == Status.widget(serverState: .error, link: link, permissionPaused: false))
        #expect(Status.widget(serverState: .listening, link: link, permissionPaused: true, widgetServerFailed: true)
            .chip.text == "Paused")
    }

    @Test("A listening server never claims OBS loaded the widget")
    func widgetDoesNotClaimOBS() {
        let status = Status.widget(serverState: .listening, link: "http://localhost:8766", permissionPaused: false)
        #expect(!status.chip.text.localizedCaseInsensitiveContains("OBS"))
        #expect(!status.chip.text.localizedCaseInsensitiveContains("connected"))
    }

    // MARK: - Chip sizing

    @Test("Every chip label is in the sizing list, so no state can resize the chip")
    func sizingLabelsCoverEveryState() {
        var rows = [
            Status.twitch(connected: true, channel: nil, permissionPaused: false),
            Status.twitch(connected: true, channel: nil, permissionPaused: false, muted: true),
            Status.twitch(connected: false, channel: nil, permissionPaused: false),
            Status.twitch(connected: true, channel: nil, permissionPaused: true),
            Status.discord(enabled: false, state: .disconnected, permissionPaused: false)
        ]
        for state in [DiscordRPCService.ConnectionState.connected, .connecting, .disconnected] {
            rows.append(Status.discord(enabled: true, state: state, permissionPaused: false))
        }
        let failures: [DiscordRPCService.ConnectionFailure] = [
            .none, .notRunning, .handshakeRejected, .socketUnavailable, .notConfigured
        ]
        for failure in failures {
            rows.append(Status.discord(enabled: true, state: .disconnected, failure: failure, permissionPaused: false))
        }
        for state in [WebSocketServerService.ServerState.listening, .starting, .error, .stopped] {
            rows.append(Status.widget(serverState: state, link: "", permissionPaused: false))
            rows.append(Status.widget(serverState: state, link: "", permissionPaused: false, trackingEnabled: false))
            rows.append(Status.widget(serverState: state, link: "", permissionPaused: false, widgetServerFailed: true))
        }
        for state in [DiscordRPCService.ConnectionState.connected, .connecting, .disconnected] {
            rows.append(Status.discord(enabled: true, state: state, permissionPaused: false, trackingEnabled: false))
        }
        for row in rows {
            #expect(Status.allLabels.contains(row.chip.text), "missing sizing label: \(row.chip.text)")
        }
    }

    // MARK: - Music permission

    @Test("Missing Music permission pauses every row, whatever its state")
    func permissionPausesEverything() {
        let rows = [
            Status.twitch(connected: true, channel: "nightowlstream", permissionPaused: true),
            Status.twitch(connected: true, channel: "nightowlstream", permissionPaused: true, muted: true),
            Status.discord(enabled: true, state: .connected, permissionPaused: true),
            Status.discord(enabled: false, state: .disconnected, permissionPaused: true),
            Status.widget(serverState: .error, link: "http://localhost:8766", permissionPaused: true)
        ]
        for row in rows {
            #expect(row.chip.text == "Paused")
            #expect(row.chip.symbol == StatusChip.StateGlyph.paused)
        }
    }

    @Test("Missing Music permission outranks the Mute switch")
    func permissionOutranksMuted() {
        let row = Status.twitch(connected: true, channel: "nightowlstream", permissionPaused: true, muted: true)
        #expect(row.chip.text == "Paused")
        #expect(row.chip.symbol == StatusChip.StateGlyph.paused)
        // Paid playback needs the same permission, so the Muted copy would be wrong.
        #expect(!row.subtitle.contains("paid requests still work"))
    }

    // MARK: - Sync Music off

    @Test(
        "Discord: Sync Music off pauses every connection state",
        arguments: [DiscordRPCService.ConnectionState.connected, .connecting, .disconnected]
    )
    func discordPausedWhileSyncOff(state: DiscordRPCService.ConnectionState) {
        let status = Status.discord(enabled: true, state: state, permissionPaused: false, trackingEnabled: false)
        #expect(status.chip.text == "Paused")
        #expect(status.chip.color == DSColor.warning)
        #expect(status.chip.symbol == StatusChip.StateGlyph.paused)
        #expect(status.subtitle == "Paused while Sync Music is off.")
    }

    @Test("Discord: the switch still reads Off while Sync Music is off")
    func discordSwitchOutranksSyncOff() {
        let status = Status.discord(enabled: false, state: .connected, permissionPaused: false, trackingEnabled: false)
        #expect(status.chip.text == "Off")
    }

    @Test(
        "Stream Widgets: Sync Music off pauses a running or starting server",
        arguments: [WebSocketServerService.ServerState.listening, .starting]
    )
    func widgetPausedWhileSyncOff(state: WebSocketServerService.ServerState) {
        let link = "http://localhost:8766"
        let status = Status.widget(serverState: state, link: link, permissionPaused: false, trackingEnabled: false)
        #expect(status.chip.text == "Paused")
        #expect(status.chip.symbol == StatusChip.StateGlyph.paused)
        #expect(status.subtitle == "Track updates are paused while Sync Music is off.")
        // A paused widget gets no song, so it must not invite adding the source.
        #expect(!status.subtitle.contains(link))
    }

    @Test(
        "Stream Widgets: Off and a failed start outrank Sync Music being off",
        arguments: [
            (WebSocketServerService.ServerState.stopped, "Off"),
            (.error, "Couldn't start")
        ]
    )
    func widgetStateOutranksSyncOff(state: WebSocketServerService.ServerState, text: String) {
        let status = Status.widget(serverState: state, link: "", permissionPaused: false, trackingEnabled: false)
        #expect(status.chip.text == text)
    }

    @Test("Missing Music permission outranks Sync Music being off")
    func permissionOutranksSyncOff() {
        let discord = Status.discord(enabled: true, state: .connected, permissionPaused: true, trackingEnabled: false)
        #expect(discord.subtitle == "Paused while Music permission is missing.")

        let widget = Status.widget(serverState: .listening, link: "", permissionPaused: true, trackingEnabled: false)
        #expect(widget.subtitle == "Track updates are paused until Music permission is restored.")
    }

    @Test("Sync Music on keeps the connection chips (the default)")
    func syncOnIsTheDefault() {
        #expect(Status.discord(enabled: true, state: .connected, permissionPaused: false, trackingEnabled: true)
            == Status.discord(enabled: true, state: .connected, permissionPaused: false))
        #expect(Status.widget(serverState: .listening, link: "x", permissionPaused: false, trackingEnabled: true)
            == Status.widget(serverState: .listening, link: "x", permissionPaused: false))
        #expect(Status.discord(enabled: true, state: .connected, permissionPaused: false).chip.text == "Connected")
    }
}
