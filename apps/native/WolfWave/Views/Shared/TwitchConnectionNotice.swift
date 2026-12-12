//
//  TwitchConnectionNotice.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-06-05.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// Inline gate notice shown when a pane's feature depends on a live Twitch
/// connection.
///
/// Twitch auth has two "not ready" states that read very differently to a
/// streamer: a sign-in that *expired* (their fault is nothing, the token just
/// aged out) versus Twitch *never being connected*. Before this, the Twitch
/// pane's Bot Commands card and the Song Requests pane each hand-rolled the same
/// `CalloutBanner(style:systemImage:)` split, and they had drifted: Song
/// Requests showed the calm blue "Connect with Twitch" info note even when the
/// sign-in had actually expired, so it never surfaced the orange "reconnect"
/// warning the Twitch pane did.
///
/// This is the one place that maps `(isConnected, reauthNeeded)` to a notice:
/// expired → `.warning` banner (orange triangle), disconnected → a ``HintRow``
/// with a lock glyph, connected-and-valid → nothing. Call sites pass copy for
/// their own feature so the wording stays specific ("…to enable song requests"
/// vs "…chat commands").
///
/// An expired sign-in is a failure the user can fix, so when the caller passes
/// `onReconnect` it renders as an ``ErrorCallout`` with a "Reconnect with
/// Twitch" button (`twitch.signInExpired`). Without a handler there is nothing
/// to press, so it stays a plain ``CalloutBanner`` note.
///
/// The never-connected state is a prerequisite, not an error, so it is a quiet
/// ``HintRow`` (no washed box that would stack under a pane's error banners).
/// When the caller passes `onConnect` (a pane outside Twitch), a small
/// link-style "Open Twitch Settings" button sits under the hint so the note is
/// never a dead end. Inside the Twitch pane, leave `onConnect` nil: the sign-in
/// button is already on screen.
///
/// ```swift
/// TwitchConnectionNotice(
///     isConnected: viewModel.channelConnected,
///     reauthNeeded: viewModel.reauthNeeded,
///     expiredMessage: "Chat commands are paused until you reconnect.",
///     disconnectedMessage: "Connect with Twitch to enable song requests.",
///     onReconnect: reconnectTwitch,
///     onConnect: openTwitchSettings
/// )
/// ```
struct TwitchConnectionNotice: View {

    // MARK: - State

    /// Which banner (if any) the current Twitch flags resolve to.
    ///
    /// Pure so the branching is unit-testable without rendering a view.
    /// `reauthNeeded` wins over `isConnected`: an expired sign-in can briefly
    /// coexist with a still-open socket, and the warning is the more urgent read.
    /// `nonisolated` so the pure resolver and its `Equatable` conformance stay
    /// callable off the main actor. The module defaults to `MainActor` isolation,
    /// which would otherwise pin this value type to the main actor and block the
    /// nonisolated unit tests from touching it.
    nonisolated enum State: Equatable {
        /// Sign-in expired; reconnect needed.
        case expired
        /// Twitch was never connected (or is not connected now).
        case disconnected
        /// Connected with a valid sign-in; renders nothing.
        case ready

        /// Maps the two flags to a state, with `reauthNeeded` taking priority.
        static func resolve(isConnected: Bool, reauthNeeded: Bool) -> State {
            if reauthNeeded { return .expired }
            if !isConnected { return .disconnected }
            return .ready
        }
    }

    // MARK: - Properties

    /// Whether Twitch chat is currently connected.
    let isConnected: Bool
    /// Whether the stored Twitch token expired and a reconnect is required.
    let reauthNeeded: Bool
    /// Copy shown when the sign-in expired (orange warning).
    let expiredMessage: String
    /// Copy shown when Twitch was never connected (secondary hint + lock glyph).
    let disconnectedMessage: String
    /// Starts the Twitch reconnect. When set, the expired state offers a
    /// "Reconnect with Twitch" button; when `nil`, it is a note with no action.
    let onReconnect: (@MainActor () -> Void)?
    /// Takes the user to the Twitch settings pane. When set, the disconnected
    /// state adds an "Open Twitch Settings" button under the hint.
    let onConnect: (@MainActor () -> Void)?
    /// UI-test identifier for the "Open Twitch Settings" button.
    let connectAccessibilityIdentifier: String

    // MARK: - Init

    /// - Parameters:
    ///   - isConnected: Whether Twitch chat is connected.
    ///   - reauthNeeded: Whether the stored sign-in expired.
    ///   - expiredMessage: Feature-specific copy for the expired state.
    ///   - disconnectedMessage: Feature-specific copy for the never-connected state.
    ///   - onReconnect: Optional reconnect handler; adds the reconnect button.
    ///   - onConnect: Optional handler that opens the Twitch pane; adds the
    ///     "Open Twitch Settings" button to the disconnected state.
    ///   - connectAccessibilityIdentifier: UI-test identifier for that button.
    init(
        isConnected: Bool,
        reauthNeeded: Bool,
        expiredMessage: String,
        disconnectedMessage: String,
        onReconnect: (@MainActor () -> Void)? = nil,
        onConnect: (@MainActor () -> Void)? = nil,
        connectAccessibilityIdentifier: String = TwitchConnectionNotice.defaultConnectIdentifier
    ) {
        self.isConnected = isConnected
        self.reauthNeeded = reauthNeeded
        self.expiredMessage = expiredMessage
        self.disconnectedMessage = disconnectedMessage
        self.onReconnect = onReconnect
        self.onConnect = onConnect
        self.connectAccessibilityIdentifier = connectAccessibilityIdentifier
    }

    // MARK: - Public Methods

    /// Stable identifier of the expired-sign-in error, shared with the Twitch
    /// pane's own `twitch.signInExpired` callout.
    nonisolated static let expiredErrorID = "twitch.signInExpired"

    /// Default UI-test identifier for the disconnected state's button. A pane
    /// that shows two notices passes its own so each stays addressable.
    nonisolated static let defaultConnectIdentifier = "twitchNoticeOpenSettingsButton"

    /// Title of the disconnected state's button.
    nonisolated static let connectButtonTitle = "Open Twitch Settings"

    /// The structured error the expired state renders when a reconnect handler
    /// is supplied.
    ///
    /// Pure and static so the copy, severity, and offered action are testable
    /// without rendering a view.
    ///
    /// - Parameter message: The caller's feature-specific expired copy. The
    ///   title already says the sign-in expired, so the message should say what
    ///   stopped working.
    /// - Returns: A warning whose only action is ``ErrorAction/reconnectTwitch``.
    nonisolated static func expiredError(message: String) -> UserFacingError {
        UserFacingError(
            id: expiredErrorID,
            title: "Twitch sign-in expired",
            cause: message,
            severity: .warning,
            actions: [.reconnectTwitch]
        )
    }

    // MARK: - Body

    @ViewBuilder
    var body: some View {
        switch State.resolve(isConnected: isConnected, reauthNeeded: reauthNeeded) {
        case .expired:
            if let onReconnect {
                ErrorCallout(error: Self.expiredError(message: expiredMessage)) { action in
                    if action == .reconnectTwitch { onReconnect() }
                }
            } else {
                CalloutBanner(expiredMessage, style: .warning)
            }
        case .disconnected:
            disconnectedNotice
        case .ready:
            EmptyView()
        }
    }
}

// MARK: - Disconnected

private extension TwitchConnectionNotice {

    /// The never-connected prerequisite: a lock ``HintRow``, plus a small
    /// link-style "Open Twitch Settings" button when `onConnect` is set.
    var disconnectedNotice: some View {
        VStack(alignment: .leading, spacing: DSSpace.s1h) {
            HintRow(disconnectedMessage, systemImage: "lock.fill")
            if let onConnect {
                // A link (accent text) navigates to another pane, the macOS idiom
                // also used by What's New. A borderless button rendered as plain
                // gray text and did not read as clickable; a bordered one added
                // height that pushed the compact queue past the UI test's scroll.
                Button(Self.connectButtonTitle) { onConnect() }
                    .buttonStyle(.link)
                    .font(.system(size: DSFont.Size.sm, weight: .medium))
                    .pointerCursor()
                    .accessibilityHint("Opens the Twitch pane, where you sign in")
                    .accessibilityIdentifier(connectAccessibilityIdentifier)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: DSSpace.s4) {
        TwitchConnectionNotice(
            isConnected: false,
            reauthNeeded: true,
            expiredMessage: "Song requests stopped. Reconnect and they pick up where they left off.",
            disconnectedMessage: "Connect with Twitch to enable song requests.",
            onReconnect: {}
        )
        TwitchConnectionNotice(
            isConnected: false,
            reauthNeeded: true,
            expiredMessage: "Your Twitch sign-in expired. Reconnect to keep song requests working.",
            disconnectedMessage: "Connect with Twitch to enable song requests."
        )
        TwitchConnectionNotice(
            isConnected: false,
            reauthNeeded: false,
            expiredMessage: "Your Twitch sign-in expired. Reconnect to keep song requests working.",
            disconnectedMessage: "Connect with Twitch to enable song requests."
        )
        TwitchConnectionNotice(
            isConnected: false,
            reauthNeeded: false,
            expiredMessage: "Your Twitch sign-in expired. Reconnect to keep song requests working.",
            disconnectedMessage: "Connect with Twitch to enable song requests.",
            onConnect: {}
        )
    }
    .padding()
    .frame(width: 480)
}
