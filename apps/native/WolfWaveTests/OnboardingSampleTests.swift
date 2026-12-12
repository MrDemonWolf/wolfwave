//
//  OnboardingSampleTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation
import Testing
import UserNotifications
@testable import WolfWave

/// The one sample song every onboarding preview shows. Its derived values must
/// come from the code the app uses for real, and every spoken label must read
/// as an example, name the song, and carry no emoji.
@MainActor
@Suite("Onboarding sample")
struct OnboardingSampleTests {

    // MARK: - Derived Values

    @Test("The chat example uses the real !song formatter")
    func songReplyMatchesFormatter() {
        #expect(
            OnboardingSample.songReply
                == StringFormatting.songReply(
                    title: OnboardingSample.title,
                    artist: OnboardingSample.artist,
                    isPaused: false
                )
        )
        #expect(OnboardingSample.songReply == "🐺 ▶️ Playing: Evening Signal by Demo Artist")
    }

    @Test("The banner example uses the real song-change content")
    func alertContentMatchesNotificationService() {
        let content = OnboardingSample.alertContent
        #expect(content.title == "Now Playing")
        #expect(content.subtitle == "Evening Signal")
        #expect(content.body == "Demo Artist · Demo Album")
    }

    @Test("The overlay example carries the sample song")
    func widgetTrackMatchesSample() {
        let track = OnboardingSample.widgetTrack
        #expect(track.track == OnboardingSample.title)
        #expect(track.artist == OnboardingSample.artist)
        #expect(track.album == OnboardingSample.album)
        #expect(track.duration == OnboardingSample.duration)
        #expect(track.elapsed == OnboardingSample.elapsed)
    }

    @Test("The sample matches the UI-test demo song")
    func sampleMatchesUITestSong() {
        #expect(OnboardingSample.title == "Evening Signal")
        #expect(OnboardingSample.artist == "Demo Artist")
        #expect(OnboardingSample.album == "Demo Album")
    }

    // MARK: - Labels

    @Test("There is one label per previewed step")
    func labelCount() {
        #expect(OnboardingSample.Label.all.count == 6)
    }

    @Test("Every label reads as an example, names the song, and has no emoji")
    func labelShape() {
        for label in OnboardingSample.Label.all {
            #expect(label.hasPrefix("Example: "), "\(label)")
            #expect(label.contains(OnboardingSample.title), "\(label)")
            #expect(!label.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(label)")
            // U+FE0F turns a plain symbol such as ▶ into an emoji.
            #expect(!label.unicodeScalars.contains { $0.value == 0xFE0F }, "\(label)")
            // VoiceOver can read these separators out as "middle dot" and
            // "single right-pointing angle quotation mark".
            #expect(!label.contains("·"), "\(label)")
            #expect(!label.contains("›"), "\(label)")
        }
    }

    @Test("The !song-off variant reads as an example and never claims a reply")
    func twitchCommandOffLabel() {
        let label = OnboardingSample.Label.twitchCommandOff
        #expect(label.hasPrefix("Example: "))
        #expect(label.contains(OnboardingSample.title))
        #expect(label.contains("does not reply"))
        #expect(!label.contains("Playing:"))
        #expect(!label.unicodeScalars.contains { $0.properties.isEmojiPresentation })
    }

    @Test("Labels follow the step order")
    func labelOrder() {
        #expect(OnboardingSample.Label.all == [
            OnboardingSample.Label.welcome,
            OnboardingSample.Label.appleMusic,
            OnboardingSample.Label.discord,
            OnboardingSample.Label.twitch,
            OnboardingSample.Label.overlay,
            OnboardingSample.Label.alerts
        ])
    }

    @Test("The banner label is read from the banner content, with the dot spoken as a comma")
    func alertsLabelUsesContent() {
        #expect(OnboardingSample.Label.alerts
            == "Example: a banner reads Now Playing, Evening Signal, Demo Artist, Demo Album.")
    }
}
