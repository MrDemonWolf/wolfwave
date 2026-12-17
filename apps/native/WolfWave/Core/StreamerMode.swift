//
//  StreamerMode.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-25.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

/// UI-only redaction helper for **Streamer Mode**.
///
/// When the user enables Streamer Mode from the tray menu, sensitive values
/// (channel name, overlay URL, WebSocket URI, auth-adjacent identifiers) are
/// swapped for opaque placeholders so the WolfWave UI is safe to show on
/// camera. It does **not** alter what is sent over the WebSocket, to Discord,
/// or to Twitch chat. Those payloads are out-of-band of the user's screen.
nonisolated enum StreamerMode {

    /// What kind of value is being masked. URLs and tokens get the longer
    /// "hidden (streamer mode)" placeholder; channel and generic values get a
    /// bare "hidden" that fits in tighter rows.
    enum Style {
        case url
        case token
        case channel
        case generic
    }

    /// The value to show in the UI for `value` given the current mode.
    ///
    /// - Returns: `value` unchanged when `isOn == false`; otherwise a
    ///   placeholder appropriate for `style`. An empty input is returned
    ///   unchanged so views can still render the "not set" empty state.
    ///
    /// Placeholders always name **why** the value is hidden so a viewer on
    /// camera (or a confused user) immediately knows it's Streamer Mode
    /// masking the value, not a bug or empty state.
    static func mask(_ value: String, style: Style, isOn: Bool) -> String {
        guard isOn, !value.isEmpty else { return value }
        switch style {
        case .url:     return "hidden (streamer mode)"
        case .token:   return "hidden (streamer mode)"
        case .channel: return "hidden"
        case .generic: return "hidden"
        }
    }

    /// Dots shown in place of a URL's `token=` value.
    static let tokenPlaceholder = String(repeating: "\u{2022}", count: 8)

    /// `url` with its `token=` query value swapped for ``tokenPlaceholder``.
    ///
    /// Applies whether or not Streamer Mode is on: the token is a credential,
    /// and the token field already hides it behind a reveal button, so a
    /// copyable address row must not print it in the clear. The host and port
    /// stay readable. Copy actions keep using the real URL.
    ///
    /// - Returns: `url` unchanged when it has no non-empty `token=` value.
    static func maskingToken(in url: String) -> String {
        guard let query = url.firstIndex(of: "?") else { return url }
        var result = String(url[...query])
        let pairs = url[url.index(after: query)...].split(separator: "&", omittingEmptySubsequences: false)
        result += pairs.map { pair in
            pair.hasPrefix("token=") && pair.count > "token=".count
                ? "token=" + tokenPlaceholder
                : String(pair)
        }.joined(separator: "&")
        return result
    }

    /// Live UserDefaults read. Prefer `@AppStorage` inside SwiftUI views so the
    /// view re-renders on flip; this is for non-SwiftUI call sites (AppKit
    /// menu rebuild, plain-Swift helpers).
    static var isEnabled: Bool {
        FeatureFlags.streamerModeEnabled
    }
}
