//
//  OnboardingPreviewComponentTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import CoreGraphics
import Foundation
import SwiftUI
import Testing
import UserNotifications
@testable import WolfWave

/// The pure parts of the onboarding example previews: the banner's content
/// copy, the flow diagram's geometry, and the overlay preview's options. No
/// view is rendered.
@MainActor
@Suite("Onboarding preview components")
struct OnboardingPreviewComponentTests {

    // MARK: - OnboardingAlertPreview

    @Test("The banner copies its text from the real song-change content")
    func alertPreviewCopiesContent() {
        let content = NotificationService.makeSongChangeContent(
            track: "Evening Signal",
            artist: "Demo Artist",
            album: "Demo Album"
        )
        let preview = OnboardingAlertPreview(content: content)
        #expect(preview.title == content.title)
        #expect(preview.subtitle == content.subtitle)
        #expect(preview.bodyText == content.body)
    }

    @Test("The example badge reads Example")
    func badgeText() {
        #expect(OnboardingPreviewFrame<EmptyView>.badgeText == "Example")
    }

    // MARK: - OnboardingFlowDiagram

    @Test("Row centers step by row height plus spacing")
    func rowCenters() {
        #expect(OnboardingFlowDiagram.rowCenters(count: 3, rowHeight: 36, spacing: 8) == [18, 62, 106])
        #expect(OnboardingFlowDiagram.rowCenters(count: 0, rowHeight: 36, spacing: 8).isEmpty)
    }

    @Test("Content height fits three rows, and the source sits on the middle row")
    func contentHeight() {
        #expect(OnboardingFlowDiagram.contentHeight == 124)
        let centers = OnboardingFlowDiagram.rowCenters(
            count: OnboardingFlowDiagram.Destination.allCases.count,
            rowHeight: OnboardingFlowDiagram.rowHeight,
            spacing: OnboardingFlowDiagram.rowSpacing
        )
        #expect(centers.count == 3)
        #expect(OnboardingFlowDiagram.contentHeight / 2 == centers[1])
    }

    @Test("Destinations stack Twitch, Discord, then the overlay")
    func destinationOrder() {
        #expect(OnboardingFlowDiagram.Destination.allCases == [.twitch, .discord, .overlay])
        #expect(OnboardingFlowDiagram.Destination.discord.detail == "Listening to WolfWave")
        #expect(OnboardingFlowDiagram.Destination.twitch.detail.contains("!song"))
    }

    // MARK: - WidgetAppearancePreview

    @Test("The default config is the shipped widget defaults")
    func widgetDefaults() {
        let defaults = WidgetAppearanceConfig.defaults
        #expect(defaults.theme == "Default")
        #expect(defaults.layout == "Horizontal")
        #expect(defaults == WidgetAppearanceConfig(
            theme: AppConstants.Widget.Defaults.theme,
            layout: AppConstants.Widget.Defaults.layout,
            textColor: AppConstants.Widget.Defaults.textColor,
            backgroundColor: AppConstants.Widget.Defaults.backgroundColor,
            fontFamily: AppConstants.Widget.Defaults.fontFamily
        ))
    }

    @Test("The stage fits one layout plus the page padding")
    func stageHeight() {
        #expect(WidgetAppearancePreview.stageHeight(fitting: "Horizontal") == 132)
        #expect(WidgetAppearancePreview.stageHeight(fitting: "NotALayout")
            == WidgetAppearancePreview.stageHeight(fitting: "Horizontal"))
    }

    @Test("Settings keeps its own demo song")
    func settingsDemoSong() {
        #expect(WidgetPreviewTrack.settingsDemo.track == "Midnight Howl")
        #expect(WidgetPreviewTrack.settingsDemo.artist == "Timber Wolf")
    }

    @Test("The track JSON round-trips and escapes a quote")
    func previewTrackJSON() throws {
        let track = WidgetPreviewTrack(
            track: "Say \"Hi\"); alert('x'); //",
            artist: "Demo Artist",
            album: "Demo Album",
            duration: 218,
            elapsed: 72
        )
        let json = try #require(track.previewJSON)
        let data = try #require(json.data(using: .utf8))
        let parsed = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(parsed["track"] as? String == track.track)
        #expect(parsed["artist"] as? String == "Demo Artist")
        #expect(parsed["album"] as? String == "Demo Album")
        #expect(parsed["duration"] as? Double == 218)
        #expect(parsed["elapsed"] as? Double == 72)
        #expect(parsed["isPlaying"] as? Bool == true)
        #expect(json.contains("\\\""))
    }
}
