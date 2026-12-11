//
//  TwitchFailure.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-10-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

extension TwitchViewModel {

    /// Builds the errors this view model can surface.
    ///
    /// Grouped in one place so the copy stays consistent and each failure keeps
    /// the action that actually fixes it. Reconnect is offered only where a new
    /// sign-in genuinely helps.
    enum Failure {
        /// The troubleshooting section for waiting paid requests.
        private static let waitingRequestsDocsAnchor = "twitch-paid-requests-waiting"

        /// The public troubleshooting page URL for a section anchor, so every
        /// "Learn more" link opens the page the same way.
        static func docsURL(anchor: String) -> String {
            "\(AppConstants.URLs.docs)/docs/troubleshooting#\(anchor)"
        }

        /// The stored grant exists but the Keychain read failed (not "no
        /// credentials"), so Try Again is offered before a new sign-in. Try
        /// Again reads the Keychain again (`RetryTarget.reloadCredentials`).
        static func keychainUnreadable() -> UserFacingError {
            UserFacingError(
                id: "twitch.keychainUnreadable",
                title: "Couldn't read your saved Twitch sign-in",
                cause: "macOS blocked WolfWave from reading the Keychain.",
                fix: "Try again. If it keeps happening, sign in once more.",
                severity: .error,
                actions: [.retry, .reportBug]
            )
        }

        /// Sign-in succeeded but the grant couldn't be saved, so it won't
        /// survive a relaunch.
        static func keychainWriteFailed() -> UserFacingError {
            UserFacingError(
                id: "twitch.keychainWriteFailed",
                title: "Couldn't save your Twitch sign-in",
                cause: "macOS blocked WolfWave from writing to the Keychain.",
                fix: "You'll be asked to sign in again next launch.",
                severity: .error,
                actions: [.reconnectTwitch, .reportBug],
                docsAnchor: "keychain-write-failed"
            )
        }

        /// Signing out could not remove the stored grant, so the account is
        /// still signed in. Says so plainly rather than implying it worked.
        static func credentialClearFailed() -> UserFacingError {
            UserFacingError(
                id: "twitch.credentialClearFailed",
                title: "Couldn't sign out of Twitch",
                cause: "macOS wouldn't let WolfWave remove the saved sign-in, "
                    + "so you are still signed in.",
                fix: "Try again. If it keeps failing, restart your Mac.",
                severity: .error,
                actions: [.retry, .reportBug],
                docsAnchor: "keychain-write-failed"
            )
        }

        /// The build has no `TWITCH_CLIENT_ID`; nothing the user does in-app
        /// can fix it, so the only action is the docs.
        static func missingClientID() -> UserFacingError {
            UserFacingError(
                id: "twitch.missingClientID",
                title: "WolfWave isn't set up for Twitch",
                cause: "This build has no Twitch Client ID.",
                fix: "Reinstall from the website, or set TWITCH_CLIENT_ID in Config.xcconfig.",
                severity: .error,
                actions: [.openDocs(anchor: "twitch-client-id")],
                docsAnchor: "twitch-client-id"
            )
        }

        /// The token was rejected (401) or could not be refreshed. Reconnect
        /// is the fix.
        static func signInExpired() -> UserFacingError {
            UserFacingError(
                id: "twitch.signInExpired",
                title: "Twitch sign-in expired",
                cause: "Chat commands stopped working.",
                fix: "Reconnect and WolfWave picks up where it left off.",
                severity: .warning,
                actions: [.reconnectTwitch],
                docsAnchor: "twitch-sign-in-expired"
            )
        }

        /// Join was attempted with no stored sign-in.
        static func noCredentials() -> UserFacingError {
            UserFacingError(
                id: "twitch.noCredentials",
                title: "Not signed in to Twitch",
                fix: "Connect with Twitch to get started.",
                severity: .info,
                actions: [.reconnectTwitch]
            )
        }

        /// Local validation of the typed channel failed.
        ///
        /// - Parameter reason: The specific rule that failed, shown as the cause.
        static func channelNameInvalid(_ reason: String) -> UserFacingError {
            UserFacingError(
                id: "twitch.channelNameInvalid",
                title: "That channel name won't work",
                cause: reason,
                severity: .error
            )
        }

        /// Twitch has no user by that login. The name is masked under Streamer
        /// Mode because this text can be on screen.
        static func channelNotFound(_ channel: String) -> UserFacingError {
            UserFacingError(
                id: "twitch.channelNotFound",
                title: "No Twitch channel by that name",
                cause: "Nothing on Twitch matches \(StreamerMode.mask(channel, style: .channel, isOn: StreamerMode.isEnabled)).",
                fix: "Check the spelling, then choose Join.",
                severity: .error,
                docsAnchor: "channel-not-found"
            )
        }

        /// Twitch accepted the sign-in and refused the lookup, so a reconnect
        /// is deliberately not offered.
        static func lookupRefused(status: Int) -> UserFacingError {
            UserFacingError(
                id: "twitch.lookupRefused",
                title: status == 429
                    ? "Your sign-in is fine, we're being rate limited"
                    : "Your sign-in is fine, Twitch isn't",
                cause: TwitchViewModel.notPermittedMessage(status: status),
                severity: .warning,
                actions: [.retry],
                docsAnchor: "sign-in-is-fine"
            )
        }

        /// Joining chat failed for a reason other than a timeout.
        ///
        /// - Parameter detail: The underlying error text, shown as the cause.
        static func connectionFailed(_ detail: String) -> UserFacingError {
            UserFacingError(
                id: "twitch.connectionFailed",
                title: "Couldn't connect to Twitch chat",
                cause: detail,
                fix: "Try again in a moment.",
                severity: .error,
                actions: [.retry]
            )
        }

        /// Joining chat timed out.
        static func connectionTimedOut() -> UserFacingError {
            UserFacingError(
                id: "twitch.connectionTimedOut",
                title: "Twitch didn't respond",
                cause: "The connection timed out. A firewall or VPN can cause this.",
                severity: .warning,
                actions: [.retry]
            )
        }

        /// Leaving the previous channel failed while switching channels.
        static func disconnectFailed() -> UserFacingError {
            UserFacingError(
                id: "twitch.disconnectFailed",
                title: "Couldn't switch channels cleanly",
                cause: "WolfWave couldn't leave the old channel.",
                fix: "Choose Join again.",
                severity: .warning,
                actions: [.retry]
            )
        }

        /// Leaving or switching is refused while a channel-point request waits
        /// in the Request Queue: its points are held until the song plays or
        /// is removed. Sign Out is the exception, because it refunds them
        /// after confirmation, so this copy points there.
        static func waitingPaidRequests() -> UserFacingError {
            UserFacingError(
                id: "twitch.waitingPaidRequests",
                title: "Channel-point requests are still waiting",
                cause: "WolfWave can't disconnect from Twitch while channel-point requests are queued.",
                fix: "Play them, or remove them from the Request Queue to refund their points, "
                    + "then try again. Signing out refunds them for you.",
                severity: .warning,
                actions: [.openDocs(anchor: waitingRequestsDocsAnchor)]
            )
        }

        /// Sign-out stopped before its refund step ran (the reward pause,
        /// setup, or live-intake wait failed first), or new requests arrived,
        /// so paid requests are still waiting and the account stays signed in.
        /// The refund step itself empties the waiting list whatever Twitch
        /// answers, so a failure after it lands in `signOutDisconnectFailed`
        /// instead. Try Again repeats the sign-out, which refunds them.
        static func signOutRefundIncomplete() -> UserFacingError {
            UserFacingError(
                id: "twitch.signOutRefundIncomplete",
                title: "Couldn't refund waiting requests",
                cause: "WolfWave stopped signing out before it could refund your waiting "
                    + "channel-point requests. They're still waiting, and you are still signed in.",
                fix: "Try again. Signing out refunds them.",
                severity: .error,
                actions: [.retry, .openDocs(anchor: waitingRequestsDocsAnchor)]
            )
        }

        /// Signing out could not take the live Twitch connection down, so the
        /// account is still signed in and online. Try Again retries the sign-out.
        ///
        /// - Parameter refundedWaitingRequests: `true` when this sign-out's
        ///   refund step removed waiting paid requests before it failed. The
        ///   copy then says so, because not everything is unchanged.
        static func signOutDisconnectFailed(refundedWaitingRequests: Bool = false) -> UserFacingError {
            UserFacingError(
                id: "twitch.signOutDisconnectFailed",
                title: "Couldn't sign out of Twitch",
                cause: "WolfWave couldn't disconnect from Twitch, so you are still signed in."
                    + (refundedWaitingRequests
                        ? " Your waiting channel-point requests were already removed and are being refunded."
                        : ""),
                fix: "Try again.",
                severity: .error,
                actions: [.retry, .reportBug]
            )
        }

        /// Switching or re-linking accounts could not take the old connection
        /// down first. Try Again restarts the sign-in, which redoes the teardown.
        static func accountSwitchDisconnectFailed() -> UserFacingError {
            UserFacingError(
                id: "twitch.accountSwitchDisconnectFailed",
                title: "Couldn't switch Twitch accounts",
                cause: "WolfWave couldn't disconnect the current account first.",
                fix: "Try signing in again.",
                severity: .warning,
                actions: [.retry]
            )
        }

        /// The single place that picks the banner for a refused teardown, so a
        /// leave, a channel switch, an account switch and a sign-out never
        /// disagree about the same state.
        ///
        /// - Parameters:
        ///   - purpose: What was being torn down.
        ///   - hasWaitingRequests: Whether paid requests are still waiting.
        ///   - refundedWaitingRequests: Whether this attempt's refund step
        ///     removed waiting requests (sign-out only). Requests still waiting
        ///     after a sign-out mean it stopped before refunding them, which
        ///     gets its own copy rather than the "play or remove them" guidance.
        static func teardownRefused(
            _ purpose: TeardownPurpose,
            hasWaitingRequests: Bool,
            refundedWaitingRequests: Bool = false
        ) -> UserFacingError {
            switch purpose {
            case .signOut:
                return hasWaitingRequests
                    ? signOutRefundIncomplete()
                    : signOutDisconnectFailed(refundedWaitingRequests: refundedWaitingRequests)
            case .accountSwitch:
                return hasWaitingRequests ? waitingPaidRequests() : accountSwitchDisconnectFailed()
            case .channelSwitch, .leaveChannel:
                return hasWaitingRequests ? waitingPaidRequests() : disconnectFailed()
            }
        }

        /// The signed-in account's user ID couldn't be resolved, so WolfWave
        /// can't tell which account it posts as.
        static func botIdentityUnresolved() -> UserFacingError {
            UserFacingError(
                id: "twitch.botIdentityUnresolved",
                title: "Couldn't confirm which account is posting",
                fix: "Reconnect with Twitch.",
                severity: .warning,
                actions: [.reconnectTwitch]
            )
        }

        /// The app delegate had no Twitch service to connect with.
        static func serviceUnavailable() -> UserFacingError {
            UserFacingError(
                id: "twitch.serviceUnavailable",
                title: "WolfWave couldn't start its Twitch connection",
                fix: "Restart WolfWave.",
                severity: .error,
                actions: [.reportBug]
            )
        }

        /// The device code timed out before the user approved it. Retrying
        /// fetches a new code, so the fix says exactly that.
        static func deviceCodeExpired() -> UserFacingError {
            UserFacingError(
                id: "twitch.deviceCodeExpired",
                title: "That code expired",
                cause: "Twitch codes last only a few minutes.",
                fix: "Get a new code and try again.",
                severity: .warning,
                actions: [.retry]
            )
        }

        /// Any other device-flow failure.
        ///
        /// - Parameter message: Human-readable reason, shown as the cause.
        static func oauth(_ message: String) -> UserFacingError {
            UserFacingError(
                id: "twitch.oauthFailed",
                title: "Twitch sign-in didn't finish",
                cause: message,
                severity: .warning,
                actions: [.retry]
            )
        }
    }

    // MARK: - Refused Teardown

    /// What was being torn down when the Twitch service refused to disconnect.
    /// It decides which banner explains the refusal and what Try Again re-runs.
    enum TeardownPurpose {
        /// A user sign-out: Try Again retries the sign-out, never a join.
        /// Sign-out refunds waiting paid requests after the user confirms.
        case signOut
        /// An OAuth account replacement: Try Again signs in again. Waiting
        /// paid requests are not refunded.
        case accountSwitch
        /// Joining a different channel. Waiting paid requests are not refunded.
        case channelSwitch
        /// Leaving the channel without signing out. Waiting paid requests are
        /// not refunded.
        case leaveChannel
    }

    /// The banner for a teardown the service refused. Reads whether paid
    /// requests are still waiting, then lets `Failure.teardownRefused` pick the
    /// copy. Join, leave, account switch, sign-out and the menu bar all call
    /// this, so they cannot disagree about the same state.
    ///
    /// - Parameters:
    ///   - purpose: What was being torn down.
    ///   - service: The service that refused. `nil` counts as no waiting requests.
    ///   - refundedWaitingRequests: Whether a sign-out's refund step removed
    ///     waiting requests before it failed.
    static func refusedTeardownFailure(
        for purpose: TeardownPurpose,
        service: TwitchChatService?,
        refundedWaitingRequests: Bool = false
    ) async -> UserFacingError {
        let hasWaitingRequests = await service?.hasWaitingChannelPointRequests() == true
        return Failure.teardownRefused(
            purpose,
            hasWaitingRequests: hasWaitingRequests,
            refundedWaitingRequests: refundedWaitingRequests)
    }

    // MARK: - Reauthorization Guard

    /// Reauthorizing needs the live service to verify the account and adopt the
    /// new token, so it fails here, before a device code is requested, rather
    /// than after the user has typed their code on Twitch. Only `startOAuth`
    /// calls it; it lives beside the failures so the already oversized view
    /// model does not grow.
    ///
    /// - Parameter reauthorization: The stored grant being reauthorized, or
    ///   `nil` for a new sign-in (which never needs the service up front).
    /// - Returns: `true` when the flow was rejected and the error is showing.
    func rejectReauthorizationWithoutService(
        _ reauthorization: TwitchCredentialStore.AccessSnapshot?
    ) -> Bool {
        guard reauthorization != nil, twitchService == nil else { return false }
        connectionError = Failure.serviceUnavailable()
        authState = .error("Twitch service isn't available.")
        return true
    }

    // MARK: - Error Presentation and Recovery

    /// Settings and the wizard keep the account controls visible if a failed
    /// sign-out leaves the grant in place. A device code always takes priority.
    var showsSignedInCard: Bool {
        switch integrationState {
        case .connected: true
        case .error: credentialsSaved
        case .notConnected, .authorizing: false
        }
    }

    /// Handles both surfaces' error buttons. Start sign-in synchronously so the
    /// presenting window owns the flow before it can request cancellation.
    func performConnectionAction(_ action: ErrorAction, for error: UserFacingError, owner: OAuthPresentationOwner) {
        switch action {
        case .reconnectTwitch:
            startOAuth(owner: owner)
        case .retry:
            connectionError = nil
            switch Self.retryTarget(for: error) {
            case .signIn:
                startOAuth(owner: owner)
            case .signOut:
                Task { @MainActor in await self.clearCredentials(refundWaitingRequests: true) }
            case .joinChannel:
                joinChannel()
            case .reloadCredentials:
                Task { @MainActor in await self.loadSavedCredentials() }
            }
        case .reportBug:
            BugReportURL.openPrefilledIssue()
        case .openDocs(let anchor):
            ExternalLink.open(Failure.docsURL(anchor: anchor))
        default:
            connectionError = nil
        }
    }

    /// What the error banner's Try Again button should re-run.
    ///
    /// `.retry` means a different thing per failure: a failed sign-in retries
    /// the sign-in, a failed sign-out retries the sign-out, and a failed
    /// Keychain read reads it again. Routing every one of them to Join (the old
    /// behavior) made Try Again on an expired code try to join a channel with
    /// no account.
    nonisolated enum RetryTarget: Equatable, Sendable {
        case signIn
        case signOut
        case joinChannel
        /// Re-read the saved sign-in (`loadSavedCredentials()`).
        case reloadCredentials
    }

    /// Maps a surfaced failure to the work its Try Again button repeats.
    nonisolated static func retryTarget(for error: UserFacingError) -> RetryTarget {
        switch error.id {
        case "twitch.oauthFailed", "twitch.deviceCodeExpired",
             "twitch.accountSwitchDisconnectFailed":
            return .signIn
        case "twitch.credentialClearFailed", "twitch.signOutDisconnectFailed",
             "twitch.signOutRefundIncomplete":
            return .signOut
        case "twitch.keychainUnreadable":
            return .reloadCredentials
        default:
            return .joinChannel
        }
    }
}
