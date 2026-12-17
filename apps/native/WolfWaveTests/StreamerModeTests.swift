//
//  StreamerModeTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-25.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import XCTest
@testable import WolfWave

/// `StreamerMode` masking rules per value kind and the toggle's persistence in
/// `DefaultsStore.store`.
final class StreamerModeTests: WolfWaveTestCase {

    // MARK: - mask: off

    func testMaskReturnsInputWhenOff() {
        let input = "https://example.com/secret?token=abc"
        for style: StreamerMode.Style in [.url, .token, .channel, .generic] {
            XCTAssertEqual(
                StreamerMode.mask(input, style: style, isOn: false),
                input,
                "style \(style) should pass through when off"
            )
        }
    }

    func testMaskReturnsEmptyForEmptyInputRegardlessOfMode() {
        for isOn in [false, true] {
            for style: StreamerMode.Style in [.url, .token, .channel, .generic] {
                XCTAssertEqual(
                    StreamerMode.mask("", style: style, isOn: isOn),
                    "",
                    "empty input must stay empty (isOn=\(isOn), style=\(style))"
                )
            }
        }
    }

    // MARK: - mask: on

    func testMaskURLOn() {
        XCTAssertEqual(
            StreamerMode.mask("http://192.168.1.42:8766", style: .url, isOn: true),
            "hidden (streamer mode)"
        )
    }

    func testMaskTokenOn() {
        let masked = StreamerMode.mask("super-secret-abcdef", style: .token, isOn: true)
        XCTAssertEqual(masked, "hidden (streamer mode)")
        XCTAssertFalse(masked.contains("super-secret"))
    }

    func testMaskChannelOn() {
        let masked = StreamerMode.mask("mychannelname", style: .channel, isOn: true)
        XCTAssertEqual(masked, "hidden")
        XCTAssertFalse(masked.contains("my"))
    }

    func testMaskGenericOn() {
        XCTAssertEqual(
            StreamerMode.mask("anything", style: .generic, isOn: true),
            "hidden"
        )
    }

    // MARK: - mask: stability across input shapes

    func testMaskOnIsStableAcrossInputShapes() {
        let inputs = [
            "a",
            String(repeating: "x", count: 5_000),
            "üñîçødé-channel",
            "https://example.com/?token=\u{1F600}"
        ]
        for input in inputs {
            for style: StreamerMode.Style in [.url, .token, .channel, .generic] {
                let masked = StreamerMode.mask(input, style: style, isOn: true)
                XCTAssertFalse(masked.isEmpty, "masked output must not be empty")
                XCTAssertNotEqual(masked, input, "masked output must differ from input")
            }
        }
    }

    // MARK: - maskingToken(in:)

    func testMaskingTokenHidesTokenButKeepsHostAndPort() {
        let token = String(repeating: "ab", count: 32)
        XCTAssertEqual(
            StreamerMode.maskingToken(in: "ws://localhost:8765/?token=\(token)"),
            "ws://localhost:8765/?token=\(StreamerMode.tokenPlaceholder)"
        )
    }

    func testMaskingTokenKeepsOtherQueryItems() {
        XCTAssertEqual(
            StreamerMode.maskingToken(in: "http://192.168.1.5:8766/?port=9000&token=secret"),
            "http://192.168.1.5:8766/?port=9000&token=\(StreamerMode.tokenPlaceholder)"
        )
        XCTAssertEqual(
            StreamerMode.maskingToken(in: "http://h:1/?token=secret&port=9000"),
            "http://h:1/?token=\(StreamerMode.tokenPlaceholder)&port=9000"
        )
    }

    func testMaskingTokenLeavesURLsWithoutATokenAlone() {
        for url in ["http://localhost:8766", "http://localhost:8766/?port=9000", "ws://h:1/?token=", "ws://h:1/?mytoken=x"] {
            XCTAssertEqual(StreamerMode.maskingToken(in: url), url)
        }
    }

    func testMaskingTokenNeverContainsTheSecret() {
        let token = String(repeating: "f", count: 64)
        XCTAssertFalse(StreamerMode.maskingToken(in: "ws://10.0.0.2:8765/?token=\(token)").contains(token))
    }

    // MARK: - isEnabled

    func testIsEnabledReadsUserDefaults() {
        let key = AppConstants.UserDefaults.streamerModeEnabled
        // Capture the object, not `bool(forKey:)`. That returns `false` for an
        // absent key, so restoring it would write an explicit `false` and leave
        // the key set where it started unset.
        let original = DefaultsStore.store.object(forKey: key)
        defer {
            if let original {
                DefaultsStore.store.set(original, forKey: key)
            } else {
                DefaultsStore.store.removeObject(forKey: key)
            }
        }

        DefaultsStore.store.set(true, forKey: key)
        XCTAssertTrue(StreamerMode.isEnabled)

        DefaultsStore.store.set(false, forKey: key)
        XCTAssertFalse(StreamerMode.isEnabled)
    }

    // MARK: - Constants registration

    func testStreamerModeKeyRegistered() {
        XCTAssertTrue(
            AppConstants.UserDefaults.allKeys.contains(AppConstants.UserDefaults.streamerModeEnabled),
            "streamerModeEnabled missing from AppConstants.UserDefaults.allKeys: reset operations and Debug inspector won't see it"
        )
    }

    func testStreamerModeNotificationRegistered() {
        XCTAssertTrue(
            AppConstants.Notifications.allNames.contains(AppConstants.Notifications.streamerModeChanged),
            "streamerModeChanged missing from AppConstants.Notifications.allNames: DEBUG firehose won't surface it"
        )
    }
}
