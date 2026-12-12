//
//  MenuStatusFormatterTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-22.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import XCTest
@testable import WolfWave

/// Pure formatting behind the tray menu: `MenuStatusFormatter` rows, queue collapsing,
/// `MenuTitleFormatting` clamping, `TwitchMenuState`, and the shared `SongRequestStrings`.
@MainActor
final class MenuStatusFormatterTests: XCTestCase {

    // MARK: - Sync Music

    func testApprovalLabelNamesSongAndRequester() {
        let item = makeTestRequestItem(title: "Howl", artist: "Gray Wolf", requesterUsername: "viewer")
        XCTAssertEqual(MenuStatusFormatter.approvalLabel(for: item), "Howl · viewer")
    }

    func testMusicStatusTracking() {
        XCTAssertEqual(MenuStatusFormatter.musicStatus(trackingEnabled: true), "Tracking")
    }

    func testMusicStatusOffWhenTrackingIsOff() {
        XCTAssertEqual(MenuStatusFormatter.musicStatus(trackingEnabled: false), "Off")
    }

    // MARK: - Twitch

    func testTwitchStatusConnectedWithChannel() {
        XCTAssertEqual(
            MenuStatusFormatter.twitchStatus(isConnected: true, channelName: "wolf"),
            "@wolf"
        )
    }

    func testTwitchStatusDisconnectedWithChannel() {
        XCTAssertEqual(
            MenuStatusFormatter.twitchStatus(isConnected: false, channelName: "wolf"),
            "Not connected"
        )
    }

    func testTwitchStatusNoChannelSaved() {
        XCTAssertEqual(
            MenuStatusFormatter.twitchStatus(isConnected: false, channelName: nil),
            "No channel set"
        )
        XCTAssertEqual(
            MenuStatusFormatter.twitchStatus(isConnected: false, channelName: ""),
            "No channel set"
        )
    }

    func testTwitchStatusMutedWhileConnected() {
        XCTAssertEqual(
            MenuStatusFormatter.twitchStatus(isConnected: true, channelName: "wolf", isMuted: true),
            "Muted"
        )
    }

    func testTwitchStatusMutedWhileDisconnectedKeepsConnectionState() {
        XCTAssertEqual(
            MenuStatusFormatter.twitchStatus(isConnected: false, channelName: "wolf", isMuted: true),
            "Not connected · Muted"
        )
        XCTAssertEqual(
            MenuStatusFormatter.twitchStatus(isConnected: false, channelName: nil, isMuted: true),
            "No channel set · Muted"
        )
    }

    // MARK: - Discord

    func testDiscordStatusOff() {
        XCTAssertEqual(
            MenuStatusFormatter.discordStatus(enabled: false, state: .connected),
            "Off"
        )
    }

    func testDiscordStatusConnected() {
        XCTAssertEqual(
            MenuStatusFormatter.discordStatus(enabled: true, state: .connected),
            "Connected"
        )
    }

    func testDiscordStatusConnecting() {
        XCTAssertEqual(
            MenuStatusFormatter.discordStatus(enabled: true, state: .connecting),
            "Reconnecting\u{2026}"
        )
    }

    func testDiscordStatusDisconnected() {
        XCTAssertEqual(
            MenuStatusFormatter.discordStatus(enabled: true, state: .disconnected),
            "Disconnected"
        )
    }

    // MARK: - Stream Widgets

    func testWidgetsStatusOff() {
        XCTAssertEqual(
            MenuStatusFormatter.widgetsStatus(enabled: false, clientCount: 5),
            "Off"
        )
    }

    func testWidgetsStatusNoConnections() {
        XCTAssertEqual(
            MenuStatusFormatter.widgetsStatus(enabled: true, clientCount: 0),
            "No connections"
        )
    }

    func testWidgetsStatusOneConnection() {
        XCTAssertEqual(
            MenuStatusFormatter.widgetsStatus(enabled: true, clientCount: 1),
            "1 connection"
        )
    }

    func testWidgetsStatusManyConnections() {
        XCTAssertEqual(
            MenuStatusFormatter.widgetsStatus(enabled: true, clientCount: 42),
            "42 connections"
        )
    }

    func testWidgetsStatusNeverNamesViewersOrPort() {
        for count in [0, 1, 3] {
            let status = MenuStatusFormatter.widgetsStatus(enabled: true, clientCount: count)
            XCTAssertFalse(status.contains("viewer"), status)
            XCTAssertFalse(status.contains(":"), status)
        }
    }

    // MARK: - Request Queue Title

    func testRequestQueueTitleWithoutPending() {
        XCTAssertEqual(MenuStatusFormatter.requestQueueTitle(pendingCount: 0), "Show Request Queue\u{2026}")
    }

    func testRequestQueueTitleCarriesPendingCount() {
        XCTAssertEqual(
            MenuStatusFormatter.requestQueueTitle(pendingCount: 2),
            "Show Request Queue (2 to approve)\u{2026}"
        )
    }

    // MARK: - Shared Song Request Strings

    func testNeedsApprovalTitleIncludesCount() {
        XCTAssertEqual(SongRequestStrings.needsApprovalTitle(count: 3), "Needs Approval (3)")
    }

    func testClearConfirmationMentionsStoppingMusicOnlyWhenThereIsSomethingToClear() {
        let populated = SongRequestStrings.clearConfirmationMessage(isQueueEmpty: false)
        let empty = SongRequestStrings.clearConfirmationMessage(isQueueEmpty: true)
        XCTAssertTrue(populated.contains("stops Music playback"))
        XCTAssertTrue(populated.contains("refunded"))
        XCTAssertFalse(empty.contains("stops Music playback"))
        XCTAssertTrue(empty.contains("Music keeps playing"))
        for message in [populated, empty] {
            XCTAssertTrue(message.lowercased().contains("songs stay in your apple music library"), message)
        }
    }

    // MARK: - Song Request Collapse Threshold

    func testCollapseEmptyQueue() {
        XCTAssertFalse(MenuStatusFormatter.shouldCollapseSongRequests(queueCount: 0, hasNowPlaying: false))
    }

    func testCollapseOnlyNowPlaying() {
        XCTAssertFalse(MenuStatusFormatter.shouldCollapseSongRequests(queueCount: 0, hasNowPlaying: true))
    }

    func testCollapseSingleQueuedNoCurrent() {
        XCTAssertFalse(MenuStatusFormatter.shouldCollapseSongRequests(queueCount: 1, hasNowPlaying: false))
    }

    func testCollapseSingleQueuedPlusCurrent() {
        XCTAssertTrue(MenuStatusFormatter.shouldCollapseSongRequests(queueCount: 1, hasNowPlaying: true))
    }

    func testCollapseTwoOrMoreQueued() {
        XCTAssertTrue(MenuStatusFormatter.shouldCollapseSongRequests(queueCount: 2, hasNowPlaying: false))
        XCTAssertTrue(MenuStatusFormatter.shouldCollapseSongRequests(queueCount: 5, hasNowPlaying: true))
    }

    // MARK: - Title Clamping

    func testClampedLeavesShortTitleAlone() {
        XCTAssertEqual(MenuTitleFormatting.clamped("Short title"), "Short title")
    }

    func testClampedLeavesExactLengthTitleAlone() {
        let text = String(repeating: "a", count: MenuTitleFormatting.maxTitleLength)
        XCTAssertEqual(MenuTitleFormatting.clamped(text), text)
    }

    func testClampedShortensLongTitleWithEllipsis() {
        let text = String(repeating: "a", count: MenuTitleFormatting.maxTitleLength + 20)
        let result = MenuTitleFormatting.clamped(text)
        XCTAssertEqual(result.count, MenuTitleFormatting.maxTitleLength)
        XCTAssertTrue(result.hasSuffix("\u{2026}"))
    }

    func testTooltipOnlyForClampedTitles() {
        XCTAssertNil(MenuTitleFormatting.tooltip(for: "Short"))
        let long = String(repeating: "b", count: MenuTitleFormatting.maxTitleLength + 1)
        XCTAssertEqual(MenuTitleFormatting.tooltip(for: long), long)
    }

    // MARK: - Twitch Menu State

    func testTwitchMenuStateEmptyHasNoCredential() {
        XCTAssertFalse(TwitchMenuState.empty.hasCredential)
        XCTAssertNil(TwitchMenuState.empty.channelName)
    }

    func testTwitchMenuStateFromNilSnapshotIsEmpty() {
        XCTAssertEqual(TwitchMenuState(snapshot: nil), .empty)
    }

    func testTwitchMenuStateFromSnapshotCarriesChannel() {
        let snapshot = TwitchCredentialStore.ConnectionSnapshot(
            revision: 1,
            accessToken: "token",
            username: "wolf",
            userID: "42",
            channelID: "wolfchannel"
        )
        let state = TwitchMenuState(snapshot: snapshot)
        XCTAssertTrue(state.hasCredential)
        XCTAssertEqual(state.channelName, "wolfchannel")
    }
}
