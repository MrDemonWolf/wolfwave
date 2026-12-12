//
//  StringFormattingSongReplyTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Testing
@testable import WolfWave

/// Pins the exact `!song` and `!last` chat wording. `getCurrentSongInfo()`,
/// `getLastSongInfo()`, and the onboarding Twitch example all render these, so
/// a change here changes what chat receives.
@Suite("Song command replies")
struct StringFormattingSongReplyTests {
    @Test("!song while playing")
    func songReplyPlaying() {
        #expect(
            StringFormatting.songReply(title: "Evening Signal", artist: "Demo Artist", isPaused: false)
                == "🐺 ▶️ Playing: Evening Signal by Demo Artist"
        )
    }

    @Test("!song while paused")
    func songReplyPaused() {
        #expect(
            StringFormatting.songReply(title: "Evening Signal", artist: "Demo Artist", isPaused: true)
                == "🐺 ⏸️ Paused: Evening Signal by Demo Artist"
        )
    }

    @Test("!last")
    func lastSongReply() {
        #expect(
            StringFormatting.lastSongReply(title: "Evening Signal", artist: "Demo Artist")
                == "🐺 Previous: Evening Signal by Demo Artist"
        )
    }
}
