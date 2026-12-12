//
//  TwitchViewModel.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-01-08.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation
import Observation
import SwiftUI

/// View model managing Twitch bot authentication, connection state, and operations.
///
/// Handles:
/// - OAuth Device Code flow
/// - Bot identity resolution
/// - Channel connection lifecycle
/// - Secure credential management via Keychain
/// - Re-authentication state tracking
///
/// All operations are @MainActor marked for UI thread safety.
///
/// Concurrency model: OAuth and join each run in one owned `Task`, fenced by a
/// generation counter (`oauthGeneration`, `joinGeneration`) so a superseded
/// flow can never write UI state or credentials after a newer one starts.
/// Account transitions (sign-in, sign-out, re-auth) always leave the old
/// service before the Keychain grant changes, and set
/// `isAccountTeardownInProgress` while they do, which locks out new flows.
/// The validation scheduler is owned by `AppDelegate`; this type only stops or
/// restarts it through the injected closures.
@MainActor
@Observable
final class TwitchViewModel {
    /// One app-lifetime owner shared by Settings and Onboarding.
    static let shared = TwitchViewModel()

    /// UI surface that presented a device-code flow. The shared view model uses
    /// this to ensure one window disappearing cannot cancel another window lifecycle.
    enum OAuthPresentationOwner: Equatable {
        /// A Settings window presentation, keyed by a per-presentation UUID.
        case settings(UUID)
        /// An onboarding wizard presentation.
        case onboarding(UUID)
        /// Default when no presenting surface is named (no production caller
        /// passes it today). Settings and onboarding cancels, which pass
        /// their own owner, never match it.
        case unspecified
    }

    // MARK: - Channel Validation State

    /// State of the channel name validation check.
    enum ChannelValidationState: Equatable {
        /// No check has run for the current text.
        case idle
        /// A Helix lookup is in flight.
        case validating
        /// Twitch confirmed the channel exists.
        case valid
        /// The name is malformed or Twitch has no such user.
        case invalid
        /// The lookup itself failed; the message says why (shown inline).
        case error(String)
    }

    // MARK: - Observable State

    /// The bot account's Twitch username, resolved after OAuth completes.
    var botUsername = ""
    /// The raw OAuth token, mirrored from the stored grant. Not rendered; the
    /// join path reads the token from `TwitchCredentialStore` instead.
    var oauthToken = ""
    /// The target Twitch channel name the bot connects to.
    var channelID = ""
    /// Whether valid credentials exist in the Keychain.
    var credentialsSaved = false
    /// Whether the bot is actively connected to a Twitch channel.
    var channelConnected = false
    /// Whether a channel join attempt is currently in progress.
    var isConnecting = false
    /// Whether the stored token has expired and the user must sign in again.
    var reauthNeeded = false
    /// Neutral, in-flight progress text ("Verifying channel…", "Connecting to
    /// Twitch…"). Never carries a failure: those are ``connectionError``.
    ///
    /// Replaces the old `statusMessage`, which was documented as "shown below
    /// the auth card" and was read by no view at all. Roughly forty carefully
    /// written failure messages went into it and were never seen. Anything
    /// stored here now renders in `TwitchSettingsView`.
    var progressMessage = ""

    /// The current failure, if any, rendered as an ``ErrorCallout``.
    ///
    /// Modelled rather than stringly-typed so the banner can offer the fix that
    /// matches the cause, instead of one generic sentence for four different
    /// problems.
    var connectionError: UserFacingError?
    /// Current state of the channel name lookup against the Twitch API.
    var channelValidationState: ChannelValidationState = .idle

    // MARK: - Auth State

    /// Tracks where the user is in the OAuth Device Code flow.
    enum AuthState: Equatable {
        /// No flow running.
        case idle
        /// Asking Twitch for a device code.
        case requestingCode
        /// Code on screen; polling until the user approves it.
        case waitingForAuth(userCode: String, verificationURI: String)
        /// Approved; saving the grant and resolving identity.
        case inProgress
        /// The flow failed. The message is for logs and tests; the user sees
        /// `connectionError`.
        case error(String)

        /// Whether the flow is actively running (requesting, waiting, or exchanging).
        var isInProgress: Bool {
            switch self {
            case .inProgress, .requestingCode, .waitingForAuth:
                return true
            default:
                return false
            }
        }

        /// The device code the user enters on Twitch, or empty if not in that state.
        var userCode: String {
            switch self {
            case .waitingForAuth(let code, _):
                return code
            default:
                return ""
            }
        }
    }

    /// High level integration states consumed by the UI to simplify view logic
    enum IntegrationState: Equatable {
        /// No stored grant and no flow running: show the sign-in button.
        case notConnected
        /// A device-code flow is running.
        case authorizing
        /// Signed in (joined or not).
        case connected
        /// `authState` is `.error`; carries its message.
        case error(String)
    }

    /// Friendly, UI-focused mapping of lower-level auth state + connection flags
    var integrationState: IntegrationState {
        if case .error(let msg) = authState {
            return .error(msg)
        }

        // Reauthorization keeps the saved grant while presenting the device code.
        if authState.isInProgress {
            return .authorizing
        }

        // Leaving the channel keeps the account signed in.
        return channelConnected || credentialsSaved ? .connected : .notConnected
    }

    /// Current OAuth authentication state
    var authState = AuthState.idle

    /// When the device code on screen stops working.
    ///
    /// Set together with `.waitingForAuth` from Twitch's `expires_in`, and
    /// cleared when a new flow starts. Kept beside ``authState`` rather than in
    /// the `.waitingForAuth` payload so existing two-value pattern matches (the
    /// onboarding Twitch step among them) keep compiling. Read it only while
    /// `authState` is `.waitingForAuth`.
    var deviceCodeExpiresAt: Date?

    /// Short countdown copy for a device code, or `nil` once it has expired.
    ///
    /// Rounds up so "about 1 min" stays on screen until the code is truly gone.
    nonisolated static func deviceCodeExpiryText(remaining: TimeInterval) -> String? {
        guard remaining > 0 else { return nil }
        let minutes = max(1, Int((remaining / 60).rounded(.up)))
        return "Expires in about \(minutes) min"
    }

    /// Cached reference to the Twitch chat service
    @ObservationIgnored private var cachedTwitchService: TwitchChatService?

    /// Long-lived consumer of `service.connectionStateChanges()`. Cancelled and
    /// replaced whenever the service reference changes.
    @ObservationIgnored private var connectionObserverTask: Task<Void, Never>?

    /// Wires the connection-state AsyncStream into `channelConnected` and seeds
    /// the initial value from the actor's nonisolated snapshot. Each call gets
    /// its own per-subscriber stream, so cancelling this view model's iteration
    /// (settings window closing) never starves other consumers.
    private func observeConnection(_ service: TwitchChatService) {
        connectionObserverTask?.cancel()
        // Register first so a transition between the snapshot and iteration is
        // buffered by AsyncStream instead of being lost.
        let stateChanges = service.connectionStateChanges()
        self.channelConnected = service.currentlyConnected
        connectionObserverTask = Task { [weak self] in
            for await isConnected in stateChanges {
                self?.channelConnected = isConnected
            }
        }
    }

    /// Reference to the Twitch chat service with fallback to AppDelegate
    var twitchService: TwitchChatService? {
        get {
            // If we have a cached service, return it
            if let cached = cachedTwitchService {
                return cached
            }

            // Otherwise, try to fetch from AppDelegate and cache it
            if let appDelegate = AppDelegate.shared,
                let service = appDelegate.twitchService
            {
                cachedTwitchService = service
                observeConnection(service)
                return service
            }

            Log.error(
                "TwitchViewModel: AppDelegate.shared is nil or service not available",
                category: .twitch)
            return nil
        }
        set {
            cachedTwitchService = newValue
            if let svc = newValue {
                observeConnection(svc)
            } else {
                connectionObserverTask?.cancel()
                connectionObserverTask = nil
            }
        }
    }

    /// Outer task that drives the overall OAuth flow (request + polling)
    @ObservationIgnored var oAuthTask: Task<Void, Never>?
    /// Supersedes UI mutations and cleanup from an older OAuth flow.
    @ObservationIgnored var oauthGeneration: UInt64 = 0
    /// Set only after the replacement flow has awaited service teardown. OAuth
    /// cancellation may invalidate this revision without racing the old reward
    /// pause; before then, generation + task cancellation are sufficient.
    @ObservationIgnored private var oauthCredentialRevision: UInt64?
    /// Presentation cancellation stops at the durable grant commit boundary.
    @ObservationIgnored private var oauthGrantCommitted = false
    /// Surface whose lifecycle currently owns device-code presentation.
    @ObservationIgnored private var oauthPresentationOwner: OAuthPresentationOwner?
    /// Owns the current validate+join pipeline so logout/account replacement can
    /// cancel it before clearing credentials and leaving the actor service.
    @ObservationIgnored private var joinTask: Task<Void, Never>?
    /// Bumped on every join start or cancel; a join task only writes UI state
    /// while its captured generation is still current.
    @ObservationIgnored private var joinGeneration: UInt64 = 0
    /// Fences identity completion from overwriting a newer channel text edit.
    @ObservationIgnored private var channelDraftGeneration: UInt64 = 0
    /// Prevents a second production surface from rehydrating over a live draft.
    @ObservationIgnored var hasLoadedSavedCredentials = false
    var isLoadingSavedCredentials = false
    /// Stops the validation owner for the account being replaced or cleared.
    @ObservationIgnored private let cancelTokenValidationSchedule:
        @MainActor @Sendable () -> Void
    /// Starts the app-lifetime validation owner immediately after a durable
    /// OAuth grant commit, before identity resolution can suspend or cancel.
    @ObservationIgnored private let restartTokenValidationSchedule:
        @MainActor @Sendable () -> Void
    /// Resolves the Twitch client ID for validation and channel joins.
    @ObservationIgnored private let twitchClientIDProvider:
        @MainActor @Sendable () -> String?
    /// Resolves configuration and constructs one test-injectable device-flow client.
    @ObservationIgnored private let makeOAuthClient:
        @MainActor @Sendable () -> (clientID: String, auth: TwitchDeviceAuth)?
    /// Injectable identity lookup keeps OAuth commit ordering deterministic in
    /// lifecycle tests without performing a live Helix request.
    @ObservationIgnored private let resolveBotIdentity:
        @MainActor @Sendable (String, String, UInt64) async throws -> Void
    /// Test-injectable account leave keeps cancellation ordering deterministic.
    @ObservationIgnored private let leaveAccountService:
        @MainActor @Sendable (TwitchChatService?, Bool, Bool) async -> Bool
    /// Prevents a replacement OAuth/join from starting while an older account
    /// teardown is still awaiting actor-owned refresh/socket cleanup.
    private(set) var isAccountTeardownInProgress = false

    /// Observer for `twitchReauthNeededChanged`; registered once by
    /// `loadSavedCredentials()`, removed in `deinit`.
    @ObservationIgnored var reauthObserver: NSObjectProtocol?
    /// Observer for `TwitchChatService.connectionStateChanged`; same lifecycle.
    @ObservationIgnored var connectionObserver: NSObjectProtocol?

    // MARK: - Initialization

    /// Creates a view model. Every parameter is a seam for tests; production
    /// uses the defaults, which call into `AppDelegate`, `TwitchChatService`,
    /// and the credential stores. Picks up the running chat service (if any)
    /// and starts observing its connection state immediately.
    ///
    /// - Parameters:
    ///   - cancelTokenValidationSchedule: Stops the app-lifetime token validator.
    ///   - restartTokenValidationSchedule: (Re)starts it for the stored grant.
    ///   - twitchClientIDProvider: Client ID for joins and validation.
    ///   - makeOAuthClient: Builds the device-flow client, or `nil` when the
    ///     build has no client ID.
    ///   - resolveBotIdentity: Looks up and stores the signed-in account's
    ///     login and user ID for a credential revision.
    ///   - leaveAccountService: Leaves the channel for an account transition;
    ///     returns `false` when teardown wasn't safe (for example an unresolved
    ///     channel-points reward), in which case credentials must be kept.
    init(
        cancelTokenValidationSchedule: @escaping @MainActor @Sendable () -> Void = {
            AppDelegate.shared?.cancelTwitchBootValidation()
        },
        restartTokenValidationSchedule: @escaping @MainActor @Sendable () -> Void = {
            AppDelegate.shared?.restartTwitchTokenValidationSchedule()
        },
        twitchClientIDProvider: @escaping @MainActor @Sendable () -> String? = {
            TwitchChatService.resolveClientID()
        },
        makeOAuthClient: @escaping @MainActor @Sendable ()
            -> (clientID: String, auth: TwitchDeviceAuth)? = {
            guard let clientID = TwitchChatService.resolveClientID(),
                  !clientID.isEmpty else { return nil }
            return (
                clientID,
                TwitchDeviceAuth(
                    clientID: clientID,
                    scopes: AppConstants.Twitch.allScopes
                )
            )
        },
        resolveBotIdentity: @escaping @MainActor @Sendable (
            String,
            String,
            UInt64
        ) async throws -> Void = { token, clientID, revision in
            try await TwitchChatService.resolveBotIdentityStatic(
                token: token,
                clientID: clientID,
                credentialRevision: revision
            )
        },
        leaveAccountService: @escaping @MainActor @Sendable (
            TwitchChatService?,
            Bool,
            Bool
        ) async -> Bool = { service, discardOpaqueRedemptionRecovery, refundWaitingRequests in
            guard let service else {
                return TwitchManagedRewardStore.snapshot() == .none
                    && (discardOpaqueRedemptionRecovery
                        || !TwitchRedemptionResolutionOutbox.shared
                            .hasOpaqueRecoveryRisk())
            }
            return await service.leaveChannel(
                allowDiscardingOpaqueRedemptionRecovery:
                    discardOpaqueRedemptionRecovery,
                refundWaitingRequests: refundWaitingRequests)
        }
    ) {
        self.cancelTokenValidationSchedule = cancelTokenValidationSchedule
        self.restartTokenValidationSchedule = restartTokenValidationSchedule
        self.twitchClientIDProvider = twitchClientIDProvider
        self.makeOAuthClient = makeOAuthClient
        self.resolveBotIdentity = resolveBotIdentity
        self.leaveAccountService = leaveAccountService
        // Immediately try to get the service reference on initialization
        if let appDelegate = AppDelegate.shared {
            self.cachedTwitchService = appDelegate.twitchService
            if let svc = appDelegate.twitchService {
                observeConnection(svc)
            }
        }
    }

    /// Cancels the active OAuth flow, waits for its old-account leave boundary,
    /// then restores validation only if no newer flow superseded this cancel.
    ///
    /// No-op when `owner` or `expectedGeneration` doesn't match the current
    /// flow, or once the grant has been durably committed (identity
    /// finalization must not be interrupted).
    func cancelOAuth(
        ifOwnedBy owner: OAuthPresentationOwner? = nil,
        expectedGeneration: UInt64? = nil
    ) async {
        if let owner, oauthPresentationOwner != owner { return }
        if let expectedGeneration, oauthGeneration != expectedGeneration { return }
        guard !oauthGrantCommitted else { return }
        let outer = oAuthTask
        let hadCredentialRevision = oauthCredentialRevision != nil
        oauthGeneration &+= 1
        let generation = oauthGeneration
        if hadCredentialRevision {
            TwitchCredentialStore.shared.supersede()
        }
        oauthCredentialRevision = nil
        oauthPresentationOwner = nil
        outer?.cancel()
        oAuthTask = nil

        if let outer {
            await outer.value
        }
        guard oauthGeneration == generation else { return }

        if outer != nil {
            restoreTokenValidationScheduleForStoredCredential()
        }
        authState = .idle
        progressMessage = ""
    }

    /// Captures the current UI flow generation before scheduling async teardown.
    /// A delayed disappearance task therefore cannot cancel a replacement flow.
    @discardableResult
    func requestOAuthCancellation(
        ifOwnedBy owner: OAuthPresentationOwner
    ) -> Task<Void, Never>? {
        guard oauthPresentationOwner == owner, oAuthTask != nil else { return nil }
        let expectedGeneration = oauthGeneration
        return Task { @MainActor [weak self] in
            await self?.cancelOAuth(
                ifOwnedBy: owner,
                expectedGeneration: expectedGeneration
            )
        }
    }

    // MARK: - Computed Properties

    /// Header chip text. Precedence: expired, joined, signed in, signed out.
    var statusChipText: String {
        if reauthNeeded { return "Sign-in expired" }
        if channelConnected { return "Connected" }
        if credentialsSaved { return "Signed in" }
        return "Not signed in"
    }

    /// Header chip tint, same precedence as `statusChipText`.
    var statusChipColor: Color {
        if reauthNeeded { return DSColor.warning }
        if channelConnected { return DSColor.success }
        // Informational tint when the app is signed in but not actively joined.
        if credentialsSaved { return DSColor.info }
        // Not signed in. `StatusChip` already renders the tint at 10% for its
        // background wash, so the token is used at full strength here.
        return DSColor.neutral
    }

    // MARK: - Public Methods

    /// Updates connection UI state from extracted notification values.
    /// A disconnect with an error message maps to a timeout or generic
    /// connection failure; a silent disconnect while expired maps to
    /// `signInExpired`; a plain disconnect shows nothing.
    func handleTwitchConnectionState(isConnected: Bool?, errorMessage: String?) {
        guard let isConnected else {
            Log.error(
                "TwitchViewModel: Notification userInfo missing or invalid", category: .twitch)
            return
        }

        self.channelConnected = isConnected
        self.isConnecting = false
        self.progressMessage = ""
        if isConnected {
            // Connected state is conveyed by the status chip, not prose.
            self.connectionError = nil
        } else {
            if let error = errorMessage {
                self.connectionError = error.contains("timed out") || error.contains("timeout")
                    ? Failure.connectionTimedOut()
                    : Failure.connectionFailed(error)
                Log.error(
                    "TwitchViewModel: Connection error - \(error)", category: .twitch)
            } else if self.reauthNeeded {
                self.connectionError = Failure.signInExpired()
                Log.warn("TwitchViewModel: UI updated - Reauth needed", category: .twitch)
            }
            // A plain disconnect is not a failure, so it clears nothing and
            // shows nothing. The chip already reads "Disconnected".
        }
    }

    // Isolated teardown cancels only resources owned by this instance.
    // App-global token validation is owned by AppDelegate, never by deinit.
    isolated deinit {
        oAuthTask?.cancel()
        joinTask?.cancel()
        connectionObserverTask?.cancel()
        if let token = reauthObserver {
            NotificationCenter.default.removeObserver(token)
        }
        if let token = connectionObserver {
            NotificationCenter.default.removeObserver(token)
        }
        cachedTwitchService = nil
    }

    /// Initiates the OAuth Device Code flow.
    ///
    /// - Requests a device code from Twitch
    /// - Shows the code to user for authorization
    /// - Polls for token approval
    /// - On success, saves credentials and resolves bot identity
    /// - On failure, displays error message to user
    ///
    /// Flow Overview:
    /// 1. Requests device code from Twitch (requires TWITCH_CLIENT_ID)
    /// 2. Displays user code for authorization
    /// 3. Polls Twitch for token while user authorizes
    /// 4. Updates UI with progress messages
    /// 5. On success, saves token to Keychain and calls handleOAuthSuccess
    ///
    /// Cancellation:
    /// - Cancels any previous OAuth flow before starting new one
    /// - Request and polling share one task, so cancelling it stops both
    /// - A `CancellationError` resets to `.idle` with an "Authorization cancelled" progress line
    ///
    /// UI State Updates:
    /// - authState cycles: idle -> requestingCode -> waitingForAuth -> inProgress, then
    ///   back to idle on success or to error(_) on failure
    /// - progressMessage carries in-flight progress; failures set connectionError
    /// - All UI updates dispatched to @MainActor
    ///
    /// Error Handling:
    /// - Missing Client ID: Shows warning and sets error state
    /// - Network/parsing errors: Handled by handleOAuthError
    /// - User denial: Caught during polling and shown as error
    /// - Timeout: Polling stops at Twitch's original device-code expiry deadline
    ///
    /// Dependencies:
    /// - Requires a `TWITCH_CLIENT_ID` baked into Info.plist (from `Config.xcconfig`)
    /// - Requires internet connectivity
    ///
    /// A new account requires teardown before the device flow starts. An
    /// expired account can authorize a fresh grant for the same Twitch user
    /// without losing its connection settings or waiting paid requests.
    ///
    /// - Parameter owner: The presenting surface. Only that surface's
    ///   `requestOAuthCancellation(ifOwnedBy:)` can cancel this flow.
    func startOAuth(owner: OAuthPresentationOwner = .unspecified) {
        guard !isAccountTeardownInProgress else { return }
        // A new attempt starts clean: an old failure must not sit above a
        // fresh code, and it must not linger if this attempt succeeds.
        connectionError = nil
        deviceCodeExpiresAt = nil

        guard let oauthClient = makeOAuthClient() else {
            connectionError = Failure.missingClientID()
            authState = .error("Missing Client ID")
            return
        }
        let clientID = oauthClient.clientID
        let helper = oauthClient.auth

        let reauthorization = reauthNeeded
            ? TwitchCredentialStore.shared.accessSnapshot()
            : nil
        guard !rejectReauthorizationWithoutService(reauthorization) else { return }
        let serviceToDisconnect = cancelJoinForAccountTransition()
        oauthGeneration &+= 1
        let generation = oauthGeneration
        oAuthTask?.cancel()
        oauthCredentialRevision = nil
        oauthGrantCommitted = false
        oauthPresentationOwner = owner
        oAuthTask = nil

        // Keep the old app-lifetime validator from re-adopting or reconnecting
        // the prior account while its replacement device flow is in progress.
        cancelTokenValidationSchedule()

        authState = .requestingCode
        progressMessage = "Getting your code\u{2026}"

        // One structured task owns both the device-code request and polling.
        oAuthTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var validationOwnershipHandled = false
            defer {
                self.endOAuthAttempt(
                    generation: generation, validationOwnershipHandled: validationOwnershipHandled)
            }
            do {
                // Account replacement owns the service lifecycle: retire the
                // existing socket before changing the credential revision, so
                // no old join or receive loop can survive under the new grant.
                if reauthorization == nil,
                   !(await self.leaveServiceForAccountTransition(serviceToDisconnect)) {
                    guard !Task.isCancelled,
                          self.oauthGeneration == generation else { return }
                    await self.showAccountTeardownRetry(.accountSwitch, service: serviceToDisconnect)
                    return
                }
                guard !Task.isCancelled, self.oauthGeneration == generation else { return }
                // Also re-reads the grant a reauth commits against: invalidating can
                // commit a held refresh rotation that swaps the stored access token.
                let reauthTarget = await self.invalidateRefreshSession(reauthorizing: reauthorization)
                guard !Task.isCancelled, self.oauthGeneration == generation else { return }
                let credentialRevision = reauthorization?.revision
                    ?? TwitchCredentialStore.shared.supersede()
                self.oauthCredentialRevision = reauthorization == nil ? credentialRevision : nil

                let response = try await helper.requestDeviceCode()
                guard !Task.isCancelled, self.oauthGeneration == generation else { return }
                self.deviceCodeExpiresAt = Date().addingTimeInterval(
                    TimeInterval(response.expiresIn))
                self.updateAuthState(
                    .waitingForAuth(
                        userCode: response.userCode,
                        verificationURI: response.verificationURIComplete
                            ?? response.verificationURI)
                )
                self.progressMessage = "Code ready. Enter it on Twitch to finish."

                // TwitchDeviceAuth owns the one monotonic expiry deadline from
                // the server response. Keep no competing UI timer here.
                let grant = try await helper.pollForToken(
                    deviceCode: response.deviceCode,
                    interval: response.interval,
                    expiresIn: response.expiresIn
                ) { [weak self] status in
                    // One weak capture site: the Task reuses the closure's weak `self`.
                    Task { @MainActor in
                        guard let self,
                              self.oauthGeneration == generation,
                              !Task.isCancelled else { return }
                        self.progressMessage = status
                    }
                }

                guard !Task.isCancelled, self.oauthGeneration == generation else { return }
                if let reauthTarget, let serviceToDisconnect {
                    validationOwnershipHandled = try await self.finishReauthorization(
                        grant,
                        clientID: clientID,
                        generation: generation,
                        expected: reauthTarget,
                        service: serviceToDisconnect)
                    return
                }
                // Unreachable for a reauthorization (the service was checked
                // before the flow started); kept so one can never fall through
                // into the new-account path.
                guard reauthorization == nil else {
                    self.connectionError = Failure.connectionFailed("Twitch service isn't available.")
                    self.authState = .error("Twitch service isn't available.")
                    return
                }
                validationOwnershipHandled = await self.handleOAuthSuccess(
                    grant: grant,
                    clientID: clientID,
                    generation: generation,
                    credentialRevision: credentialRevision
                )
            } catch is CancellationError {
                guard self.oauthGeneration == generation else { return }
                self.progressMessage = "Authorization cancelled"
                self.authState = .idle
            } catch let error as TwitchDeviceAuthError {
                guard !Task.isCancelled, self.oauthGeneration == generation else { return }
                await self.handleOAuthError(error, generation: generation)
            } catch {
                guard !Task.isCancelled, self.oauthGeneration == generation else { return }
                await self.handleOAuthError(
                    .unknown(error.localizedDescription),
                    generation: generation
                )
            }
        }
    }

    /// Clears the per-attempt OAuth state when a device flow ends, unless a
    /// newer attempt has already taken over.
    ///
    /// - Parameters:
    ///   - generation: The OAuth generation of the attempt that is ending.
    ///   - validationOwnershipHandled: `true` when the success path already
    ///     settled token validation, so it must not be restored here.
    private func endOAuthAttempt(generation: UInt64, validationOwnershipHandled: Bool) {
        guard oauthGeneration == generation else { return }
        oAuthTask = nil
        oauthCredentialRevision = nil
        oauthPresentationOwner = nil
        if !validationOwnershipHandled {
            // Restore whichever durable grant survived only when the
            // success path did not already settle validation ownership.
            restoreTokenValidationScheduleForStoredCredential()
        }
    }

    /// Marks a channel edit as an uncommitted UI draft. The draft becomes
    /// canonical only after Join validates that the channel exists.
    func channelDraftChanged() {
        guard !isAccountTeardownInProgress else { return }
        channelDraftGeneration &+= 1
        Preferences.clearPendingImportedTwitchChannelName()
        channelValidationState = .idle
        joinGeneration &+= 1
        joinTask?.cancel()
        joinTask = nil
        isConnecting = false
    }

    /// Clears all stored Twitch credentials and resets state.
    ///
    /// Order: stop validation and cancel in-flight join / OAuth, invalidate the
    /// refresh session, leave the service, then delete the Keychain grant
    /// (channel included). If leaving or deleting fails, credentials are kept,
    /// validation is restored, and a retry banner is shown.
    ///
    /// - Parameters:
    ///   - refundWaitingRequests: Refund channel-point requests still waiting
    ///     on Twitch before leaving. Only a confirmed sign-out passes `true`.
    ///   - discardOpaqueRedemptionRecovery: Allow leaving even when
    ///     paid-redemption recovery state can't be resolved. Only the factory
    ///     reset passes `true`.
    /// - Returns: `true` when the account was fully signed out.
    @discardableResult
    func clearCredentials(
        refundWaitingRequests: Bool = false,
        discardOpaqueRedemptionRecovery: Bool = false
    ) async -> Bool {
        guard !isAccountTeardownInProgress else { return false }
        isAccountTeardownInProgress = true
        defer { isAccountTeardownInProgress = false }
        cancelTokenValidationSchedule()
        // Cancel task/UI owners synchronously, but do not supersede the
        // credential revision until the old service transport is fully gone.
        let service = cancelJoinForAccountTransition()
        oauthGeneration &+= 1
        oAuthTask?.cancel()
        oAuthTask = nil
        oauthCredentialRevision = nil
        oauthGrantCommitted = false
        await TwitchTokenRefresher.invalidateSession()
        // Count refunds across the leave: a failure after the refund step must
        // not read as "nothing changed", and one before it must not claim a refund.
        let refundsBefore = await service?.signOutRefundedRequestCount ?? 0
        guard await leaveServiceForAccountTransition(
            service,
            discardOpaqueRedemptionRecovery: discardOpaqueRedemptionRecovery,
            refundWaitingRequests: refundWaitingRequests
        ) else {
            restoreTokenValidationScheduleForStoredCredential()
            let refundsAfter = await service?.signOutRefundedRequestCount ?? 0
            await showAccountTeardownRetry(
                .signOut, service: service, refundedWaitingRequests: refundsAfter > refundsBefore)
            return false
        }
        do {
            try TwitchCredentialStore.shared.clearCredentials(
                includingChannel: true)
        } catch {
            restoreTokenValidationScheduleForStoredCredential()
            showCredentialDeletionRetry(error)
            return false
        }

        // Clear all state only after the Keychain transaction commits.
        botUsername = ""
        oauthToken = ""
        channelID = ""
        Preferences.clearPendingImportedTwitchChannelName()
        credentialsSaved = false
        setReauthFlag(false)
        progressMessage = ""
        connectionError = nil
        authState = .idle
        channelValidationState = .idle
        isConnecting = false
        channelConnected = false
        return true
    }

    /// Joins the configured Twitch channel with the saved bot credentials.
    ///
    /// Prerequisites:
    /// - OAuth token must be saved in Keychain (from completed OAuth flow)
    /// - Channel name must be set and valid (alphanumeric, ≤25 chars, lowercase)
    /// - TWITCH_CLIENT_ID must be available
    ///
    /// Validation:
    /// - Checks token presence in Keychain
    /// - Normalizes channel name (trimmed, lowercased)
    /// - Validates length (max 25 chars per Twitch limits)
    /// - Verifies Client ID is configured
    ///
    /// Connection Process:
    /// 1. Validates the draft channel against Twitch
    /// 2. Safely drains and leaves the prior EventSub broadcaster
    /// 3. Commits the validated channel with credential compare-and-swap
    /// 4. Establishes the replacement EventSub WebSocket connection
    /// 5. Updates UI state on success/failure
    ///
    /// UI Updates:
    /// - Success: clears any error, sets channelConnected=true
    /// - Failure: Shows error message with reason, keeps channelConnected=false
    /// - All updates dispatched to @MainActor
    ///
    /// Error Handling:
    /// - Local checks (empty, too long, bad characters, no client ID, no
    ///   grant) fail synchronously with a `connectionError`
    /// - Lookup results map to `channelValidationState` plus a matching banner
    /// - `TwitchChatService.ConnectionError` and other errors become
    ///   `Failure.connectionFailed`
    /// - A cancelled or superseded join (newer join, teardown, credential
    ///   change) exits silently
    ///
    /// The canonical channel remains unchanged if validation or safe teardown
    /// fails, so reconnect owners never observe an unvalidated draft.
    ///
    func joinChannel() {
        guard !isAccountTeardownInProgress else { return }
        guard !authState.isInProgress else {
            progressMessage = "Finish or cancel Twitch sign-in before joining a channel."
            return
        }
        joinTask?.cancel()
        joinGeneration &+= 1
        let generation = joinGeneration
        isConnecting = true

        let channelDraft = channelID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !channelDraft.isEmpty else {
            connectionError = Failure.channelNameInvalid("Enter the channel WolfWave should join.")
            isConnecting = false
            return
        }

        guard channelDraft.count <= 25 else {
            connectionError = Failure.channelNameInvalid("Twitch names are 25 characters or fewer.")
            isConnecting = false
            return
        }

        guard let channel = TwitchChatService.normalizedChannelName(channelDraft) else {
            connectionError = Failure.channelNameInvalid("Use only letters, numbers, or underscores.")
            channelValidationState = .invalid
            isConnecting = false
            return
        }

        guard let clientID = twitchClientIDProvider(), !clientID.isEmpty else {
            connectionError = Failure.missingClientID()
            isConnecting = false
            return
        }

        guard let credential = TwitchCredentialStore.shared.connectionSnapshot() else {
            connectionError = Failure.noCredentials()
            Log.error("TwitchViewModel: No OAuth token found", category: .twitch)
            isConnecting = false
            return
        }

        joinTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.joinGeneration == generation {
                    self.joinTask = nil
                }
            }
            do {
                // Access the service property which will fetch from AppDelegate if needed
                guard let service = self.twitchService else {
                    self.connectionError = Failure.serviceUnavailable()
                    self.isConnecting = false
                    Log.error(
                        "TwitchViewModel: twitchService property returned nil", category: .twitch)
                    return
                }

                // Validate channel exists before attempting connection
                self.channelValidationState = .validating
                self.progressMessage = "Verifying channel..."

                let validationResult = await service.validateChannelExists(
                    channel, token: credential.accessToken, clientID: clientID)
                guard !Task.isCancelled,
                      self.joinGeneration == generation,
                      !self.isAccountTeardownInProgress,
                      TwitchCredentialStore.shared.connectionSnapshot() == credential else {
                    throw CancellationError()
                }

                switch validationResult {
                case .exists:
                    break
                case .notFound:
                    self.channelValidationState = .invalid
                    self.connectionError = Failure.channelNotFound(channel)
                    self.isConnecting = false
                    return
                case .authenticationFailed:
                    self.channelValidationState = .error("Authentication failed")
                    self.connectionError = Failure.signInExpired()
                    self.isConnecting = false
                    return
                case .notPermitted(let status):
                    // Twitch accepted the sign-in and refused the lookup, so
                    // reconnecting would not help. Say which it was.
                    self.channelValidationState = .error(Self.notPermittedMessage(status: status))
                    self.connectionError = Failure.lookupRefused(status: status)
                    self.isConnecting = false
                    return
                case .error(let message):
                    self.channelValidationState = .error(message)
                    self.connectionError = Failure.connectionFailed(message)
                    self.isConnecting = false
                    return
                }

                // Quiesce and drain the old broadcaster before publishing the
                // new canonical channel. This keeps the old managed reward from
                // accepting a paid redemption in the commit-to-disconnect gap.
                guard await self.leaveServiceForAccountTransition(service) else {
                    let failure = await Self.refusedTeardownFailure(for: .channelSwitch, service: service)
                    guard self.joinGeneration == generation else { return }
                    self.channelValidationState = .error("Could not safely disconnect")
                    self.connectionError = failure
                    self.isConnecting = false
                    return
                }
                guard !Task.isCancelled,
                      self.joinGeneration == generation,
                      !self.isAccountTeardownInProgress,
                      TwitchCredentialStore.shared.connectionSnapshot() == credential else {
                    throw CancellationError()
                }

                guard let committedCredential = try TwitchCredentialStore.shared
                    .commitChannelID(channel, expected: credential) else {
                    throw CancellationError()
                }
                Preferences.clearPendingImportedTwitchChannelName()
                self.restartTokenValidationSchedule()
                self.channelValidationState = .valid

                Log.info(
                    "TwitchViewModel: Twitch service found, starting connection to channel: \(channel)",
                    category: .twitch)

                self.progressMessage = "Connecting to Twitch..."

                await service.setShouldSendConnectionMessageOnSubscribe(true)
                guard !Task.isCancelled,
                      self.joinGeneration == generation,
                      !self.isAccountTeardownInProgress,
                      TwitchCredentialStore.shared.connectionSnapshot() == committedCredential else {
                    throw CancellationError()
                }

                try await service.connectToChannel(
                    channelName: channel,
                    token: committedCredential.accessToken,
                    clientID: clientID,
                    expectedCredentialRevision: committedCredential.revision
                )

                // Don't set channelConnected here - it will be set by the notification
                // from the service when the EventSub session is actually established
                guard self.joinGeneration == generation else { return }
                self.progressMessage = "Waiting for connection..."
            } catch is CancellationError {
                if self.joinGeneration == generation {
                    self.isConnecting = false
                }
                return
            } catch let error as TwitchChatService.ConnectionError {
                guard self.joinGeneration == generation else { return }
                self.connectionError = Failure.connectionFailed(error.localizedDescription)
                self.channelConnected = false
                self.isConnecting = false
            } catch {
                guard self.joinGeneration == generation else { return }
                self.connectionError = Failure.connectionFailed(error.localizedDescription)
                self.channelConnected = false
                self.isConnecting = false
            }
        }
    }

    /// Maps a token-validation result onto the re-auth flag without conflating
    /// an outage with an expired grant. Internal so the credential-preservation
    /// rule has direct regression coverage without a live Twitch request.
    func applyTokenValidationResult(_ result: TwitchChatService.TokenValidationResult) {
        // Only Twitch's explicit invalid-token response may expire the local
        // session. Outages and missing scopes never touch credentials or the
        // re-auth flag.
        guard result == .invalid else { return }
        setReauthFlag(true)
    }

    /// Leaves the connected Twitch channel and closes the EventSub connection,
    /// keeping the account signed in.
    ///
    /// Runs `TwitchChatService.leaveChannel()` on a task. On success sets
    /// `channelConnected = false`; if the service reports the leave wasn't safe,
    /// shows the reason and leaves the flag alone. With no service it just
    /// clears the flag.
    ///
    /// Main-actor isolated like the rest of the type.
    func leaveChannel() {
        guard let service = twitchService else {
            channelConnected = false
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            if await service.leaveChannel() {
                self.channelConnected = false
            } else {
                self.connectionError = await Self.refusedTeardownFailure(for: .leaveChannel, service: service)
            }
        }
    }

    // MARK: - Private Methods

    // MARK: - Error Construction

    // The `Failure` error builder lives in TwitchFailure.swift.

    /// Copy for a channel lookup Twitch accepted the credentials for but
    /// refused to answer.
    ///
    /// `GET /helix/users` needs no scope, so reaching this at all means the
    /// sign-in is good. Each message leads with that, because the instinct
    /// otherwise is to reconnect, which cannot help.
    nonisolated static func notPermittedMessage(status: Int) -> String {
        switch status {
        case 429:
            return "Your sign-in is fine. Twitch is rate limiting us, so try again in a moment."
        case 500...599:
            return "Your sign-in is fine. Twitch is having trouble right now."
        default:
            return "Your sign-in is fine, but Twitch refused the lookup (HTTP \(status))."
        }
    }

    /// Cancels any join that belongs to the old account before an OAuth/manual
    /// replacement starts. The returned actor is then awaited for transport
    /// teardown by the owning structured task.
    private func cancelJoinForAccountTransition() -> TwitchChatService? {
        joinGeneration &+= 1
        joinTask?.cancel()
        joinTask = nil
        isConnecting = false
        return twitchService
    }

    /// Account replacement/clear may destroy the last credentials able to hold
    /// the managed reward. A newer explicit join supersedes the pending leave;
    /// in that case preserve Keychain state and ask the user to retry instead of
    /// clearing credentials under a live replacement session.
    private func leaveServiceForAccountTransition(
        _ service: TwitchChatService?,
        discardOpaqueRedemptionRecovery: Bool = false,
        refundWaitingRequests: Bool = false
    ) async -> Bool {
        await leaveAccountService(service, discardOpaqueRedemptionRecovery, refundWaitingRequests)
    }

    /// Surfaces a failed account teardown. Asks `service` whether paid
    /// requests are still waiting (`refusedTeardownFailure`), then shows one
    /// of: the waiting-paid-requests banner (or, for a sign-out, the "stopped
    /// before refunding" banner), or the purpose-specific disconnect banner. Either way it sets
    /// `authState = .error` so the card leaves its in-progress state. The
    /// result is dropped when the OAuth generation changed or the task was
    /// cancelled while the service was being asked.
    ///
    /// - Parameters:
    ///   - purpose: What was being torn down.
    ///   - service: The service that refused. `nil` counts as no waiting requests.
    ///   - refundedWaitingRequests: Whether a sign-out's refund step removed
    ///     waiting requests, so the banner doesn't imply nothing changed.
    private func showAccountTeardownRetry(
        _ purpose: TeardownPurpose,
        service: TwitchChatService?,
        refundedWaitingRequests: Bool = false
    ) async {
        let generation = oauthGeneration
        let failure = await Self.refusedTeardownFailure(
            for: purpose, service: service, refundedWaitingRequests: refundedWaitingRequests)
        guard !Task.isCancelled, oauthGeneration == generation else { return }
        connectionError = failure
        authState = .error(failure.title)
    }

    /// Surfaces a Keychain delete failure during sign-out or re-auth. The
    /// account is still signed in at this point.
    private func showCredentialDeletionRetry(_ error: Error) {
        let message = "Could not clear saved Twitch credentials. Please try again."
        connectionError = Failure.credentialClearFailed()
        authState = .error(message)
        Log.error(
            "TwitchViewModel: Keychain credential deletion failed - \(error.localizedDescription)",
            category: .twitch)
    }

    /// Installs exactly one validation owner for whichever durable grant
    /// survived an OAuth cancellation/failure, or leaves validation stopped
    /// when there is no stored account.
    func restoreTokenValidationScheduleForStoredCredential() {
        do {
            if try KeychainService.loadTwitchCredentialGrantChecked().accessToken == nil {
                cancelTokenValidationSchedule()
            } else {
                restartTokenValidationSchedule()
            }
        } catch {
            // A read error is uncertainty, not confirmed absence. Retain a
            // validator owner so a durable token cannot be abandoned silently.
            Log.warn(
                "TwitchViewModel: Conservatively restoring token validation "
                    + "after a Keychain read failure",
                category: .twitch
            )
            restartTokenValidationSchedule()
        }
    }

    /// Updates the published authorization state. Centralized so the
    /// observable-mutation site is consistent in the future when telemetry or
    /// additional side effects are added.
    private func updateAuthState(_ state: AuthState) {
        authState = state
    }

    /// Single write path for the re-auth flag: updates the observable
    /// property, persists via `Preferences.setTwitchReauthNeeded`, and posts
    /// `.twitchReauthNeededChanged` so every observer (menu bar, other view
    /// model instances) stays in sync.
    private func setReauthFlag(_ value: Bool) {
        reauthNeeded = value
        Preferences.setTwitchReauthNeeded(value)
        NotificationCenter.default.post(
            name: Notification.Name.twitchReauthNeededChanged,
            object: nil
        )
    }

    /// Stores a freshly-issued OAuth token in the Keychain, clears the
    /// re-auth flag, and resolves the bot identity (username + user ID) via
    /// Helix so subsequent EventSub subscriptions have everything they need.
    ///
    /// If a channel is pending (a restored backup's hint, else the visible
    /// field), it is validated with the new token first and committed together
    /// with the grant only when Twitch confirms it exists. A failed check keeps
    /// the sign-in and shows the reason.
    ///
    /// - Parameters:
    ///   - grant: Token response from the device flow; must carry a refresh token.
    ///   - clientID: Twitch developer client ID used to mint the token.
    ///   - generation: The OAuth generation that produced the grant; any
    ///     mismatch means a newer flow owns the UI and this one bails.
    ///   - credentialRevision: Revision from `supersede()`; the commit is a
    ///     compare-and-swap against it.
    /// - Returns: `true` when this method settled token-validation ownership
    ///   (so the caller's `defer` must not restore it again); `false` only when
    ///   it bailed before doing anything.
    @discardableResult
    func handleOAuthSuccess(
        grant: TwitchTokenResponse,
        clientID: String,
        generation: UInt64,
        credentialRevision: UInt64
    ) async -> Bool {
        defer {
            if oauthGeneration == generation {
                oauthGrantCommitted = false
            }
        }
        guard !Task.isCancelled, oauthGeneration == generation else { return false }
        guard let refreshToken = grant.refreshToken, !refreshToken.isEmpty else {
            let message = "OAuth response did not include a refresh token."
            connectionError = Failure.oauth("Twitch didn't return a refresh token.")
            authState = .error(message)
            restoreTokenValidationScheduleForStoredCredential()
            return true
        }
        let initialChannelDraftGeneration = channelDraftGeneration
        cancelTokenValidationSchedule()
        authState = .inProgress
        progressMessage = "Saving credentials\u{2026}"
        let pendingImportedChannel = Preferences.pendingImportedTwitchChannelName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let visibleChannel = channelID
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let channelCandidateWasPending = !pendingImportedChannel.isEmpty
        let channelCandidate = channelCandidateWasPending
            ? pendingImportedChannel
            : (visibleChannel.isEmpty ? nil : visibleChannel)
        var configuredChannel: String?
        var preserveVisibleChannelDraft = false

        if let channelCandidate {
            if TwitchChatService.normalizedChannelName(channelCandidate) == nil {
                preserveVisibleChannelDraft = !channelCandidateWasPending
                channelValidationState = .invalid
                connectionError = Failure.channelNameInvalid("Update it and choose Join.")
            } else {
                channelValidationState = .validating
                progressMessage = "Verifying channel..."
                let validationResult = await twitchService?.validateChannelExists(
                    channelCandidate,
                    token: grant.accessToken,
                    clientID: clientID
                ) ?? .error("Twitch service not initialized")
                guard !Task.isCancelled, oauthGeneration == generation else { return true }

                let currentPendingChannel = Preferences.pendingImportedTwitchChannelName
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                let currentVisibleChannel = channelID
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                let candidateIsCurrent = channelCandidateWasPending
                    ? currentPendingChannel == channelCandidate
                    : currentPendingChannel.isEmpty
                        && currentVisibleChannel == channelCandidate

                if candidateIsCurrent {
                    switch validationResult {
                    case .exists:
                        configuredChannel = channelCandidate
                        channelValidationState = .valid
                    case .notFound:
                        preserveVisibleChannelDraft = !channelCandidateWasPending
                        channelValidationState = .invalid
                        connectionError = Failure.channelNotFound(channelCandidate)
                    case .authenticationFailed:
                        preserveVisibleChannelDraft = !channelCandidateWasPending
                        channelValidationState = .error("Authentication failed")
                        connectionError = Failure.signInExpired()
                    case .notPermitted(let status):
                        preserveVisibleChannelDraft = !channelCandidateWasPending
                        channelValidationState = .error(Self.notPermittedMessage(status: status))
                        connectionError = Failure.lookupRefused(status: status)
                    case .error:
                        preserveVisibleChannelDraft = !channelCandidateWasPending
                        channelValidationState = .error("Channel verification failed")
                        connectionError = Failure.connectionFailed(
                            "The channel couldn't be verified.")
                    }
                } else {
                    preserveVisibleChannelDraft = !channelCandidateWasPending
                    channelValidationState = .idle
                }
            }
        }

        do {
            guard try TwitchCredentialStore.shared.commitDeviceGrant(
                grant,
                channelID: configuredChannel,
                expectedRevision: credentialRevision
            ) else {
                return true
            }
            // From this durable boundary onward, presentation lifecycle cannot
            // cancel identity finalization and strand a partial stored grant.
            oauthGrantCommitted = true
            oauthCredentialRevision = nil
            oauthPresentationOwner = nil
            // Install the new app-lifetime owner before any cancellable identity
            // lookup so a committed grant is never left without validation.
            restartTokenValidationSchedule()
            guard !Task.isCancelled, oauthGeneration == generation else { return true }
            oauthToken = grant.accessToken
            if channelCandidateWasPending, configuredChannel != nil {
                Preferences.clearPendingImportedTwitchChannelName()
            }
        } catch {
            Log.error(
                "TwitchViewModel: Failed to save OAuth token: \(error.localizedDescription)",
                category: .twitch
            )
            connectionError = Failure.keychainWriteFailed()
            authState = .error(error.localizedDescription)
            restoreTokenValidationScheduleForStoredCredential()
            return true
        }

        // Resolve bot identity. The committed grant already has an app-lifetime
        // validation owner even if this follow-up lookup fails or is cancelled.
        do {
            try await resolveBotIdentity(
                grant.accessToken,
                clientID,
                credentialRevision)
            guard !Task.isCancelled, oauthGeneration == generation else { return true }
            let committedGrant = try KeychainService.loadTwitchCredentialGrantChecked()
            guard committedGrant.accessToken == grant.accessToken else {
                throw CancellationError()
            }
            guard let username = committedGrant.username, !username.isEmpty else {
                throw TwitchChatService.ConnectionError.invalidCredentials
            }
            botUsername = username
            if channelDraftGeneration == initialChannelDraftGeneration,
               !preserveVisibleChannelDraft {
                channelID = committedGrant.channelID ?? ""
            }
            setReauthFlag(false)
            credentialsSaved = true
            // Sign-in finished. Any problem found while promoting the channel
            // already set `connectionError`, which the pane renders; success
            // needs no prose because the status chip flips to connected.
            progressMessage = ""
            authState = .idle
            await twitchService?.replayPendingRedemptionResolutions()
        } catch is CancellationError {
            guard oauthGeneration == generation else { return true }
            oauthToken = ""
            botUsername = ""
            credentialsSaved = false
            progressMessage = ""
            authState = .idle
            return true
        } catch {
            guard !Task.isCancelled, oauthGeneration == generation else { return true }
            Log.error(
                "TwitchViewModel: Failed to resolve bot identity: \(error.localizedDescription)",
                category: .twitch
            )
            connectionError = Failure.botIdentityUnresolved()
            authState = .error(error.localizedDescription)
        }
        return true
    }

    /// Verifies the device grant before mutating the saved account. A different
    /// Twitch user cannot inherit outstanding paid requests or their reward.
    ///
    /// The commit expects the grant stored now (`expected.stored`); the
    /// identity check and token adoption use the grant the live service still
    /// holds (`expected.snapshot`). See `invalidateRefreshSession(reauthorizing:)`.
    private func finishReauthorization(
        _ grant: TwitchTokenResponse,
        clientID: String,
        generation: UInt64,
        expected: ReauthorizationTarget,
        service: TwitchChatService
    ) async throws -> Bool {
        authState = .inProgress
        progressMessage = "Verifying your Twitch account…"
        let identity = try await service.fetchBotIdentity(token: grant.accessToken, clientID: clientID)
        guard !Task.isCancelled, oauthGeneration == generation else { return false }
        guard identity.userID == expected.snapshot.userID else {
            connectionError = Failure.oauth("Authorize WolfWave with the Twitch account already signed in.")
            authState = .error("The Twitch account did not match.")
            return false
        }
        do {
            guard try TwitchCredentialStore.shared.commitReauthorizedGrant(
                grant,
                verifiedUserID: identity.userID,
                replacing: expected.stored
            ) else {
                connectionError = Failure.oauth("Your saved credentials changed. Try signing in again.")
                authState = .error("Couldn't update the saved Twitch sign-in.")
                return false
            }
        } catch {
            connectionError = Failure.keychainWriteFailed()
            authState = .error("Couldn't update the saved Twitch sign-in.")
            return false
        }

        oauthGrantCommitted = true
        defer {
            if oauthGeneration == generation { oauthGrantCommitted = false }
        }
        oauthPresentationOwner = nil
        oauthToken = grant.accessToken
        credentialsSaved = true
        setReauthFlag(false)
        progressMessage = ""
        authState = .idle
        let adopted = await service.adoptRefreshedAccessCredential(
            expected.snapshot.accessExpectation.replacingAccessToken(grant.accessToken),
            replacing: expected.snapshot.accessExpectation)
        if !adopted {
            // The grant is saved, but the live service holds some other token.
            // The validation restart below re-reads the stored grant; log it
            // so a stale-token 401 on a refund replay can be traced.
            Log.warn(
                "TwitchViewModel: Service did not adopt the reauthorized token; "
                    + "validation will re-read the stored grant",
                category: .twitch)
        }
        guard oauthGeneration == generation else { return true }
        restartTokenValidationSchedule()
        await service.replayPendingRedemptionResolutions()
        return true
    }

    /// Maps a `TwitchDeviceAuthError` onto the error model and transitions the
    /// auth state machine to `.error` for UI display.
    ///
    /// The two "still working on it" cases are progress, not failure: the
    /// device-code flow polls, and Twitch asking us to wait or slow down is the
    /// protocol behaving normally. Rendering those as errors made a healthy
    /// sign-in look broken.
    ///
    /// - Parameters:
    ///   - error: Failure produced by the device-code OAuth flow.
    ///   - generation: The flow that failed; ignored if superseded.
    private func handleOAuthError(
        _ error: TwitchDeviceAuthError,
        generation: UInt64
    ) async {
        guard !Task.isCancelled, oauthGeneration == generation else { return }

        switch error {
        case .authorizationPending:
            progressMessage = "Waiting for you to authorize on Twitch\u{2026}"
            return
        case .slowDown:
            progressMessage = "Waiting for Twitch\u{2026}"
            return
        default:
            break
        }

        let message: String
        let failure: UserFacingError
        switch error {
        case .accessDenied:
            message = "You declined the authorization on Twitch."
            failure = Failure.oauth(message)
        case .expiredToken:
            message = "That sign-in code expired. Codes last only a few minutes."
            failure = Failure.deviceCodeExpired()
        case .invalidClient:
            message = "This build's Twitch Client ID was rejected."
            failure = Failure.missingClientID()
        default:
            message = error.localizedDescription
            failure = Failure.oauth(message)
        }
        progressMessage = ""
        connectionError = failure
        authState = .error(message)
    }

    // deinit handled above to remove all observers
}
