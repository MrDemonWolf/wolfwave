//
//  DiscordIdlePresenceTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-06-01.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import XCTest
@testable import WolfWave

/// Covers the opt-in idle activity payload, the preview card's mode helpers
/// that gate what renders when nothing is playing, and how the Discord
/// connection maps to the preview mode and the status chip.
@MainActor
final class DiscordIdlePresenceTests: XCTestCase {

    // MARK: - buildIdleActivity

    func test_idleActivity_isListeningType() {
        let activity = DiscordPresenceBuilder.buildIdleActivity()
        XCTAssertEqual(activity["type"] as? Int, AppConstants.Discord.listeningActivityType)
    }

    func test_idleActivity_usesIdleCopy() {
        let activity = DiscordPresenceBuilder.buildIdleActivity()
        XCTAssertEqual(activity["details"] as? String, AppConstants.Discord.idleDetails)
        XCTAssertEqual(activity["state"] as? String, AppConstants.Discord.idleState)
    }

    func test_idleActivity_hasNoButtonsOrTimestamps() {
        let activity = DiscordPresenceBuilder.buildIdleActivity()
        // Idle is a static marker. No clickable buttons and no live ticker.
        XCTAssertNil(activity["status_display_type"])
        XCTAssertNil(activity["details_url"])
        XCTAssertNil(activity["state_url"])
        XCTAssertNil(activity["buttons"])
        XCTAssertNil(activity["timestamps"])
    }

    func test_idleActivity_usesWolfWaveLogoWithAppleMusicBadge() {
        let activity = DiscordPresenceBuilder.buildIdleActivity()
        let assets = activity["assets"] as? [String: String]
        // Idle: WolfWave logo as the large image, Apple Music demoted to the
        // small source badge, so idle reads distinctly from active playback.
        XCTAssertEqual(assets?["large_image"], "wolfwave")
        XCTAssertEqual(assets?["large_text"], "WolfWave")
        XCTAssertEqual(assets?["small_image"], "apple_music")
        XCTAssertEqual(assets?["small_text"], "Apple Music")
    }

    // MARK: - Mode helpers

    func testPreviewShowsProgressOnlyWhenPlaying() {
        XCTAssertTrue(DiscordPreviewCard.Mode.playing.showsProgress)
        XCTAssertFalse(DiscordPreviewCard.Mode.paused.showsProgress)
        XCTAssertFalse(DiscordPreviewCard.Mode.idleActivity.showsProgress)
        XCTAssertFalse(DiscordPreviewCard.Mode.stopped.showsProgress)
    }

    func test_mode_showsTrack_onlyForPlayingAndPaused() {
        XCTAssertTrue(DiscordPreviewCard.Mode.playing.showsTrack)
        XCTAssertTrue(DiscordPreviewCard.Mode.paused.showsTrack)
        XCTAssertFalse(DiscordPreviewCard.Mode.stopped.showsTrack)
        XCTAssertFalse(DiscordPreviewCard.Mode.musicClosed.showsTrack)
        XCTAssertFalse(DiscordPreviewCard.Mode.discordOffline.showsTrack)
        XCTAssertFalse(DiscordPreviewCard.Mode.idleActivity.showsTrack)
    }

    func test_mode_showsListeningHeader_forActivityModes() {
        // "Listening to WolfWave" only when an activity is actually on the
        // profile: playing, paused, or the opt-in idle marker.
        XCTAssertTrue(DiscordPreviewCard.Mode.playing.showsListeningHeader)
        XCTAssertTrue(DiscordPreviewCard.Mode.paused.showsListeningHeader)
        XCTAssertTrue(DiscordPreviewCard.Mode.idleActivity.showsListeningHeader)
        XCTAssertFalse(DiscordPreviewCard.Mode.stopped.showsListeningHeader)
        XCTAssertFalse(DiscordPreviewCard.Mode.musicClosed.showsListeningHeader)
        XCTAssertFalse(DiscordPreviewCard.Mode.discordOffline.showsListeningHeader)
    }

    func test_discordUnavailable_sharesOfflineFlags() {
        // Same empty layout as .discordOffline, so the card height never jumps
        // between connecting, failed, and not running.
        for failed in [false, true] {
            let mode = DiscordPreviewCard.Mode.discordUnavailable(failed: failed)
            XCTAssertEqual(mode.showsTrack, DiscordPreviewCard.Mode.discordOffline.showsTrack)
            XCTAssertEqual(
                mode.showsListeningHeader,
                DiscordPreviewCard.Mode.discordOffline.showsListeningHeader
            )
        }
    }

    // MARK: - Connection to preview mode

    /// Shorthand for the static mapping under test.
    private func connectionMode(
        enabled: Bool = true,
        _ state: DiscordRPCService.ConnectionState,
        _ failure: DiscordRPCService.ConnectionFailure = .none
    ) -> DiscordPreviewCard.Mode? {
        DiscordSettingsView.connectionPreviewMode(presenceEnabled: enabled, state: state, failure: failure)
    }

    func test_connectionMode_connectedDefersToPlayback() {
        XCTAssertNil(connectionMode(.connected))
    }

    func test_connectionMode_presenceOffIsOffline() {
        XCTAssertEqual(connectionMode(enabled: false, .connected), .discordOffline)
        XCTAssertEqual(connectionMode(enabled: false, .disconnected), .discordOffline)
    }

    func test_connectionMode_onlyNotRunningSaysDiscordIsClosed() {
        XCTAssertEqual(connectionMode(.disconnected, .notRunning), .discordOffline)
    }

    func test_connectionMode_noFailureYetIsConnecting() {
        // Nothing has failed: the card must not claim Discord is closed.
        XCTAssertEqual(connectionMode(.disconnected, .none), .discordUnavailable(failed: false))
        XCTAssertEqual(connectionMode(.connecting), .discordUnavailable(failed: false))
    }

    func test_connectionMode_refusedUnreachableNotConfiguredAreFailures() {
        for failure: DiscordRPCService.ConnectionFailure in [.handshakeRejected, .socketUnavailable, .notConfigured] {
            XCTAssertEqual(connectionMode(.disconnected, failure), .discordUnavailable(failed: true), "\(failure)")
        }
    }

    // MARK: - Status chip

    func test_statusChip_presenceOffReadsOff() {
        let chip = DiscordSettingsView.connectionChip(presenceEnabled: false, state: .disconnected, failure: .none)
        XCTAssertEqual(chip.text, "Off")
        XCTAssertEqual(chip.symbol, StatusChip.StateGlyph.off)
        XCTAssertEqual(chip.color, DSColor.neutral)
    }

    func test_statusChip_notRunningIsExpectedAbsence() {
        let chip = DiscordSettingsView.connectionChip(presenceEnabled: true, state: .disconnected, failure: .notRunning)
        XCTAssertEqual(chip.text, "Discord not running")
        XCTAssertEqual(chip.symbol, StatusChip.StateGlyph.off)
        XCTAssertEqual(chip.color, DSColor.neutral)
    }

    func test_statusChip_refusedUsesErrorTint() {
        let chip = DiscordSettingsView.connectionChip(
            presenceEnabled: true, state: .disconnected, failure: .handshakeRejected
        )
        XCTAssertEqual(chip.text, "Refused")
        XCTAssertEqual(chip.symbol, StatusChip.StateGlyph.error)
        XCTAssertEqual(chip.color, DSColor.error)
    }

    /// Discord is open but its socket isn't answering yet, which is usual while it
    /// starts. WolfWave keeps retrying, so this is a warning, not a refusal.
    func test_statusChip_unreachableSocketUsesWarningTint() {
        let chip = DiscordSettingsView.connectionChip(
            presenceEnabled: true, state: .disconnected, failure: .socketUnavailable
        )
        XCTAssertEqual(chip.text, "Can't reach")
        XCTAssertEqual(chip.symbol, StatusChip.StateGlyph.error)
        XCTAssertEqual(chip.color, DSColor.warning)
    }

    /// A build without a Discord client ID is a setup problem, not a refusal:
    /// error glyph, warning tint.
    func test_statusChip_notConfiguredUsesWarningTint() {
        let chip = DiscordSettingsView.connectionChip(
            presenceEnabled: true, state: .disconnected, failure: .notConfigured
        )
        XCTAssertEqual(chip.text, "Not configured")
        XCTAssertEqual(chip.symbol, StatusChip.StateGlyph.error)
        XCTAssertEqual(chip.color, DSColor.warning)
    }

    func test_statusChip_everyLabelIsInSizingLabels() {
        let states: [DiscordRPCService.ConnectionState] = [.disconnected, .connecting, .connected]
        let failures: [DiscordRPCService.ConnectionFailure] = [
            .none, .notRunning, .handshakeRejected, .socketUnavailable, .notConfigured
        ]
        for enabled in [false, true] {
            for state in states {
                for failure in failures {
                    let chip = DiscordSettingsView.connectionChip(
                        presenceEnabled: enabled, state: state, failure: failure
                    )
                    XCTAssertTrue(DiscordSettingsView.statusChipLabels.contains(chip.text), chip.text)
                }
            }
        }
    }
}
