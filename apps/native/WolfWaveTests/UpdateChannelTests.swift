//
//  UpdateChannelTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-06-10.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Testing
@testable import WolfWave

/// Coverage for the `UpdateChannel` value type that backs the Stable/Nightly
/// Sparkle channel selector.
struct UpdateChannelTests {

    @Test func rawValuesAreStableStrings() {
        // These strings are persisted in UserDefaults; changing them would orphan
        // every existing user's stored channel. Lock them down.
        #expect(UpdateChannel.stable.rawValue == "stable")
        #expect(UpdateChannel.nightly.rawValue == "nightly")
    }

    @Test func allCasesAreStableThenNightly() {
        #expect(UpdateChannel.allCases == [.stable, .nightly])
    }

    @Test func fromRawValueParsesKnownValues() {
        #expect(UpdateChannel.from(rawValue: "stable") == .stable)
        #expect(UpdateChannel.from(rawValue: "nightly") == .nightly)
    }

    @Test func fromRawValueFallsBackToStable() {
        #expect(UpdateChannel.from(rawValue: nil) == .stable)
        #expect(UpdateChannel.from(rawValue: "") == .stable)
        #expect(UpdateChannel.from(rawValue: "beta") == .stable)
        #expect(UpdateChannel.from(rawValue: "STABLE") == .stable) // case-sensitive
    }

    @Test func idMatchesRawValue() {
        #expect(UpdateChannel.stable.id == "stable")
        #expect(UpdateChannel.nightly.id == "nightly")
    }

    /// The settings pane keys "still on a Nightly build" off this check, so a
    /// nightly on the Stable channel isn't shown as "Up to date". The strings
    /// match what `scripts/version.sh` stamps for each channel.
    @Test(arguments: [
        ("2.2.1-nightly+a1b2c3d", true),
        ("2.1.0-nightly+4c36bef", true),
        ("2.2.0", false),
        ("2.2.1", false),
        ("0.0.0", false),
    ])
    func nightlyVersionDetection(version: String, isNightly: Bool) {
        #expect(AppConstants.AppInfo.isNightlyVersion(version) == isNightly)
    }

    @Test func latestReleaseURLPointsAtReleasesLatest() {
        #expect(AppConstants.URLs.githubLatestRelease == AppConstants.URLs.githubReleases + "/latest")
    }
}
