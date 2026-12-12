//
//  HistoryStatsSettingsCopyTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Testing
@testable import WolfWave

/// Pins the History & Stats pane's pure copy helpers: the retention footnote
/// under Keep for and the one-line VoiceOver label of a Recently played or
/// Top row.
@Suite("History & Stats settings copy")
struct HistoryStatsSettingsCopyTests {

    /// Forever (0 days) must not claim that old plays clear automatically.
    @Test func foreverRetentionSaysPlaysAreKept() {
        #expect(HistoryStatsSettingsView.retentionFootnote(days: 0) == "Plays are kept until you clear them.")
    }

    /// A positive window names the snapped number of days.
    @Test(arguments: [30, 90, 365])
    func timedRetentionNamesTheWindow(days: Int) {
        #expect(
            HistoryStatsSettingsView.retentionFootnote(days: days)
                == "Plays older than \(days) days clear automatically."
        )
    }

    /// Missing and empty parts are dropped so VoiceOver never reads a stray comma.
    @Test func rowLabelSkipsMissingAndEmptyParts() {
        let label = HistoryStatsSettingsView.rowAccessibilityLabel(parts: ["1", "Name", nil, "", "12 plays"])
        #expect(label == "1, Name, 12 plays")
    }

    /// No parts at all reads as an empty label, not a separator.
    @Test func rowLabelWithNoPartsIsEmpty() {
        #expect(HistoryStatsSettingsView.rowAccessibilityLabel(parts: [nil, ""]).isEmpty)
    }
}
