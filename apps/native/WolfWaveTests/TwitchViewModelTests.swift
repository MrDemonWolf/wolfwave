//
//  TwitchViewModelTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-02-13.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Testing
import Foundation
import SwiftUI
@testable import WolfWave

/// Comprehensive test suite for TwitchViewModel
@Suite("Twitch ViewModel Tests")
@MainActor
struct TwitchViewModelTests {
    
    // MARK: - Initialization Tests
    
    @Test("ViewModel initializes with default state")
    func testInitialization() async throws {
        let viewModel = TwitchViewModel()
        
        #expect(viewModel.botUsername == "")
        #expect(viewModel.oauthToken == "")
        #expect(viewModel.channelID == "")
        #expect(viewModel.credentialsSaved == false)
        #expect(viewModel.channelConnected == false)
        #expect(viewModel.isConnecting == false)
        #expect(viewModel.reauthNeeded == false)
        #expect(viewModel.progressMessage == "")
        #expect(viewModel.channelValidationState == .idle)
        #expect(viewModel.authState == .idle)
    }
    
    // MARK: - Auth State Tests
    
    @Test("Auth state isInProgress computed property works")
    func testAuthStateIsInProgress() async throws {
        let viewModel = TwitchViewModel()
        
        // Idle should not be in progress
        viewModel.authState = .idle
        #expect(!viewModel.authState.isInProgress)
        
        // Requesting code should be in progress
        viewModel.authState = .requestingCode
        #expect(viewModel.authState.isInProgress)
        
        // Waiting for auth should be in progress
        viewModel.authState = .waitingForAuth(userCode: "ABC123", verificationURI: "https://twitch.tv/activate")
        #expect(viewModel.authState.isInProgress)
        
        // In progress should be in progress
        viewModel.authState = .inProgress
        #expect(viewModel.authState.isInProgress)
        
        // Error should not be in progress
        viewModel.authState = .error("Test error")
        #expect(!viewModel.authState.isInProgress)
    }
    
    @Test("Auth state userCode extraction works")
    func testAuthStateUserCode() async throws {
        let viewModel = TwitchViewModel()
        
        // No user code when idle
        viewModel.authState = .idle
        #expect(viewModel.authState.userCode == "")
        
        // User code present when waiting
        viewModel.authState = .waitingForAuth(userCode: "ABCD-1234", verificationURI: "https://twitch.tv/activate")
        #expect(viewModel.authState.userCode == "ABCD-1234")
        
        // No user code in error state
        viewModel.authState = .error("Test error")
        #expect(viewModel.authState.userCode == "")
    }
    
    // MARK: - Integration State Tests

    @Test("An imported channel without saved credentials gets the normal sign-in instructions")
    func importWithoutSavedSignIn() {
        let viewModel = TwitchViewModel()
        viewModel.reauthNeeded = true
        let settings = TwitchSettingsView(viewModel: viewModel, oauthOwner: .settings(UUID()))
        #expect(!viewModel.showsSignedInCard)
        #expect(settings.authCardHeader.title == "Connect WolfWave to your Twitch account")
        #expect(!settings.authCardHeader.subtitle.contains("expired"))

        viewModel.authState = .waitingForAuth(userCode: "ABC123", verificationURI: "https://twitch.tv/activate")
        #expect(settings.authCardHeader.title == "Authorize WolfWave with Twitch")
    }
    
    @Test("Integration state reflects connection status")
    func testIntegrationStateConnected() async throws {
        let viewModel = TwitchViewModel()
        
        // Not connected initially
        switch viewModel.integrationState {
        case .notConnected:
            #expect(true)
        default:
            Issue.record("Expected notConnected state")
        }
        
        // Connected when channel is connected
        viewModel.channelConnected = true
        switch viewModel.integrationState {
        case .connected:
            #expect(true)
        default:
            Issue.record("Expected connected state")
        }
    }
    
    @Test("Integration state reflects auth progress")
    func testIntegrationStateAuthorizing() async throws {
        let viewModel = TwitchViewModel()
        
        // Authorizing when requesting code
        viewModel.authState = .requestingCode
        switch viewModel.integrationState {
        case .authorizing:
            #expect(true)
        default:
            Issue.record("Expected authorizing state")
        }
        
        // Authorizing when waiting for auth
        viewModel.authState = .waitingForAuth(userCode: "ABC", verificationURI: "https://test.com")
        switch viewModel.integrationState {
        case .authorizing:
            #expect(true)
        default:
            Issue.record("Expected authorizing state")
        }
    }
    
    @Test("A saved Twitch account can present a new device code")
    func testIntegrationStateAuthorizingWithSavedGrant() {
        let viewModel = TwitchViewModel()
        viewModel.credentialsSaved = true
        viewModel.channelConnected = true
        viewModel.authState = .waitingForAuth(userCode: "ABC", verificationURI: "https://twitch.tv/activate")

        #expect(viewModel.integrationState == .authorizing)
    }

    @Test("Integration state reflects errors")
    func testIntegrationStateError() async throws {
        let viewModel = TwitchViewModel()
        
        viewModel.authState = .error("Test error message")
        
        switch viewModel.integrationState {
        case .error(let message):
            #expect(message == "Test error message")
        default:
            Issue.record("Expected error state")
        }
    }
    
    // MARK: - Status Chip Tests
    
    @Test("Status chip text reflects state")
    func testStatusChipText() async throws {
        let viewModel = TwitchViewModel()
        
        // Not signed in
        #expect(viewModel.statusChipText == "Not signed in")
        
        // Signed in
        viewModel.credentialsSaved = true
        #expect(viewModel.statusChipText == "Signed in")
        
        // Connected
        viewModel.channelConnected = true
        #expect(viewModel.statusChipText == "Connected")
        
        // Reauth needed (highest priority)
        viewModel.reauthNeeded = true
        #expect(viewModel.statusChipText == "Sign-in expired")
    }
    
    @Test("Status chip color reflects state")
    func testStatusChipColor() async throws {
        let viewModel = TwitchViewModel()
        
        // Not signed in = neutral, at full strength (StatusChip washes it to 10%)
        #expect(viewModel.statusChipColor == DSColor.neutral)
        
        // Signed in but not joined = info
        viewModel.credentialsSaved = true
        #expect(viewModel.statusChipColor == DSColor.info)
        
        // Connected = success
        viewModel.channelConnected = true
        #expect(viewModel.statusChipColor == DSColor.success)
        
        // Reauth needed = warning (highest priority)
        viewModel.reauthNeeded = true
        #expect(viewModel.statusChipColor == DSColor.warning)
    }
    
    // MARK: - Channel Validation State Tests

    @Test("A refused Join lookup offers a channel retry without asking the user to sign in", .isolatedKeychainBackend)
    func joinLookupRefused() async throws {
        try await SharedTestStateIsolation.withIsolatedSharedState {
            try KeychainService.saveTwitchCredentialGrant(.init(
                accessToken: "access", refreshToken: "refresh",
                username: "wolfbot", userID: "42", channelID: "original"))
            let viewModel = TwitchViewModel(twitchClientIDProvider: { "client" })
            viewModel.twitchService = TwitchChatService(helixHTTPClient: HTTPClient(
                session: MockURLProtocol.makeSession { request in
                    (MockURLProtocol.httpResponse(for: request, status: 503), Data())
                }
            ))
            viewModel.credentialsSaved = true
            viewModel.channelID = "other_channel"
            viewModel.joinChannel()

            let finished = await waitUntil(timeout: .seconds(3)) { !viewModel.isConnecting }
            #expect(finished)
            let failure = try #require(viewModel.connectionError)
            #expect(failure.id == "twitch.lookupRefused")
            #expect(TwitchViewModel.retryTarget(for: failure) == .joinChannel)
            #expect(viewModel.showsSignedInCard)
            #expect(!viewModel.reauthNeeded)
            #expect(try KeychainService.loadTwitchCredentialGrantChecked().channelID == "original")
        }
    }
    
    @Test("Channel validation state enum equality works")
    func testChannelValidationStateEquality() async throws {
        #expect(TwitchViewModel.ChannelValidationState.idle == .idle)
        #expect(TwitchViewModel.ChannelValidationState.validating == .validating)
        #expect(TwitchViewModel.ChannelValidationState.valid == .valid)
        #expect(TwitchViewModel.ChannelValidationState.invalid == .invalid)
        #expect(TwitchViewModel.ChannelValidationState.error("msg1") == .error("msg1"))
        #expect(TwitchViewModel.ChannelValidationState.error("msg1") != .error("msg2"))
    }
    
    @Test("Temporary token validation failure preserves credentials and reauth state")
    func testTemporaryValidationFailurePreservesSession() async {
        await SharedTestStateIsolation.withIsolatedSharedState {
            let viewModel = TwitchViewModel()
            viewModel.oauthToken = "stored-token"
            viewModel.botUsername = "stored-bot"
            viewModel.credentialsSaved = true
            viewModel.reauthNeeded = false

            viewModel.applyTokenValidationResult(.temporarilyUnavailable)

            #expect(viewModel.oauthToken == "stored-token")
            #expect(viewModel.botUsername == "stored-bot")
            #expect(viewModel.credentialsSaved)
            #expect(!viewModel.reauthNeeded)
        }
    }

    @Test("Only definitive token invalidation sets reauth")
    func testDefinitiveValidationFailureSetsReauth() async {
        await SharedTestStateIsolation.withIsolatedSharedState {
            let viewModel = TwitchViewModel()
            viewModel.credentialsSaved = true

            viewModel.applyTokenValidationResult(.valid)
            #expect(!viewModel.reauthNeeded)

            viewModel.applyTokenValidationResult(.invalid)
            #expect(viewModel.reauthNeeded)
            #expect(viewModel.credentialsSaved)
        }
    }

    // MARK: - Clear Credentials Tests
    
    @Test("Clear credentials resets all state")
    func testClearCredentials() async throws {
        await SharedTestStateIsolation.withIsolatedSharedState {
            let viewModel = TwitchViewModel()

            // Set some state
            viewModel.botUsername = "testbot"
            viewModel.oauthToken = "test_token"
            viewModel.channelID = "testchannel"
            viewModel.credentialsSaved = true
            viewModel.reauthNeeded = true
            viewModel.progressMessage = "Test status"
            viewModel.connectionError = TwitchViewModel.Failure.waitingPaidRequests()
            viewModel.authState = .inProgress
            viewModel.channelValidationState = .valid

            // Clear credentials
            await viewModel.clearCredentials()

            // Verify all state is reset
            #expect(viewModel.botUsername == "")
            #expect(viewModel.oauthToken == "")
            #expect(viewModel.channelID == "")
            #expect(viewModel.credentialsSaved == false)
            #expect(viewModel.reauthNeeded == false)
            #expect(viewModel.progressMessage == "")
            #expect(viewModel.connectionError == nil)
            #expect(viewModel.authState == .idle)
            #expect(viewModel.channelValidationState == .idle)
        }
    }

    // MARK: - Cancel OAuth Tests
    
    @Test("Cancel OAuth resets state")
    func testCancelOAuth() async throws {
        let viewModel = TwitchViewModel()
        
        viewModel.authState = .waitingForAuth(userCode: "ABC123", verificationURI: "https://test.com")
        viewModel.progressMessage = "Waiting for auth..."
        
        await viewModel.cancelOAuth()
        
        #expect(viewModel.authState == .idle)
        #expect(viewModel.progressMessage == "")
    }
}

// MARK: - Sign-in Flow Clarity

/// Pure copy and routing helpers behind the Twitch pane's sign-in flow.
@Suite("Twitch ViewModel sign-in helpers")
@MainActor
struct TwitchViewModelSignInHelperTests {

    @Test("Expiry text rounds up to whole minutes and hides once expired")
    func deviceCodeExpiryText() {
        #expect(TwitchViewModel.deviceCodeExpiryText(remaining: 600) == "Expires in about 10 min")
        #expect(TwitchViewModel.deviceCodeExpiryText(remaining: 61) == "Expires in about 2 min")
        #expect(TwitchViewModel.deviceCodeExpiryText(remaining: 5) == "Expires in about 1 min")
        #expect(TwitchViewModel.deviceCodeExpiryText(remaining: 0) == nil)
        #expect(TwitchViewModel.deviceCodeExpiryText(remaining: -30) == nil)
    }

    @Test("Try Again re-runs the work the failure was about")
    func retryTargetRouting() {
        #expect(TwitchViewModel.retryTarget(for: TwitchViewModel.Failure.oauth("declined")) == .signIn)
        #expect(TwitchViewModel.retryTarget(for: TwitchViewModel.Failure.deviceCodeExpired()) == .signIn)
        #expect(TwitchViewModel.retryTarget(for: TwitchViewModel.Failure.credentialClearFailed()) == .signOut)
        // A channel change that couldn't leave the old channel retries the join.
        #expect(TwitchViewModel.retryTarget(for: TwitchViewModel.Failure.disconnectFailed()) == .joinChannel)
        // A sign-out that couldn't disconnect retries the sign-out: it must
        // never rejoin and put the account being removed back online.
        #expect(
            TwitchViewModel.retryTarget(for: TwitchViewModel.Failure.signOutDisconnectFailed()) == .signOut)
        // An account switch or re-auth that couldn't disconnect signs in again.
        #expect(
            TwitchViewModel.retryTarget(for: TwitchViewModel.Failure.accountSwitchDisconnectFailed()) == .signIn)
        #expect(
            TwitchViewModel.retryTarget(for: TwitchViewModel.Failure.connectionFailed("boom")) == .joinChannel)
        // A Keychain read that failed reads it again. Joining instead checks
        // the channel field, which is still empty, and blames the channel name.
        #expect(
            TwitchViewModel.retryTarget(for: TwitchViewModel.Failure.keychainUnreadable()) == .reloadCredentials)
    }

    @Test("An expired code offers a fresh sign-in, not a generic failure")
    func expiredCodeFailure() {
        let failure = TwitchViewModel.Failure.deviceCodeExpired()
        #expect(failure.id == "twitch.deviceCodeExpired")
        #expect(failure.actions == [.retry])
        #expect(failure.severity == .warning)
    }
}

/// Drives `startOAuth()` against a stubbed device-code endpoint. Holds the
/// shared-state lock because the flow touches the Keychain seam and the
/// process-wide credential revision.
@Suite("Twitch ViewModel OAuth start", .serialized, .isolatedSharedTestState)
@MainActor
struct TwitchViewModelOAuthStartTests {

    /// Device-code endpoint answers with a 10-minute code; the token endpoint
    /// keeps saying "authorization pending" so the flow parks in
    /// `.waitingForAuth` until the test cancels it.
    private func makeViewModel() -> TwitchViewModel {
        let auth = TwitchDeviceAuth(
            clientID: "client",
            scopes: AppConstants.Twitch.allScopes,
            session: MockURLProtocol.makeSession { request in
                if request.url?.path.hasSuffix("/device") == true {
                    let json = #"{"device_code":"DEV","user_code":"WXYZ","#
                        + #""verification_uri":"https://twitch.tv/activate","#
                        + #""expires_in":600,"interval":5}"#
                    return (MockURLProtocol.httpResponse(for: request, status: 200), Data(json.utf8))
                }
                let pending = #"{"status":400,"message":"authorization_pending"}"#
                return (MockURLProtocol.httpResponse(for: request, status: 400), Data(pending.utf8))
            }
        )
        return TwitchViewModel(
            cancelTokenValidationSchedule: {},
            restartTokenValidationSchedule: {},
            makeOAuthClient: { ("client", auth) },
            leaveAccountService: { _, _, _ in true }
        )
    }

    @Test("startOAuth clears a stale error before the new attempt")
    func startOAuthClearsStaleError() async throws {
        let viewModel = makeViewModel()
        viewModel.connectionError = TwitchViewModel.Failure.oauth("Old failure")
        viewModel.authState = .error("Old failure")

        viewModel.startOAuth()

        #expect(viewModel.connectionError == nil)
        #expect(viewModel.authState == .requestingCode)
        #expect(viewModel.progressMessage == "Getting your code\u{2026}")

        let flow = viewModel.oAuthTask
        await viewModel.cancelOAuth()
        await flow?.value
    }

    @Test("A waiting device code carries its expiry")
    func authStateCarriesExpiry() async throws {
        let viewModel = makeViewModel()
        let before = Date()

        viewModel.startOAuth()
        let flow = viewModel.oAuthTask
        let waiting = await waitUntil(timeout: .seconds(3)) {
            viewModel.authState.userCode == "WXYZ"
        }
        #expect(waiting)

        let expiresAt = try #require(viewModel.deviceCodeExpiresAt)
        let lifetime = expiresAt.timeIntervalSince(before)
        #expect(lifetime > 590 && lifetime <= 601)

        await viewModel.cancelOAuth()
        await flow?.value
    }

    @Test("Retrying a sign-in from the wizard keeps cancellation with the wizard")
    func retrySignInKeepsOwner() async throws {
        let viewModel = makeViewModel()
        let owner = TwitchViewModel.OAuthPresentationOwner.onboarding(UUID())
        let failure = TwitchViewModel.Failure.deviceCodeExpired()
        viewModel.connectionError = failure
        viewModel.performConnectionAction(.retry, for: failure, owner: owner)

        let flow = try #require(viewModel.oAuthTask)
        #expect(viewModel.connectionError == nil)
        #expect(viewModel.requestOAuthCancellation(ifOwnedBy: .settings(UUID())) == nil)
        let cancellation = try #require(viewModel.requestOAuthCancellation(ifOwnedBy: owner))
        await cancellation.value
        await flow.value
        #expect(viewModel.authState == .idle)
    }
}

/// Try Again on "Couldn't read your saved Twitch sign-in". Holds the shared-state
/// lock because loading reads the re-auth flag from `DefaultsStore`, and binds its
/// own Keychain backend so the injected read failure reaches only this test.
@Suite("Twitch ViewModel Keychain read retry", .isolatedSharedTestState)
@MainActor
struct TwitchViewModelKeychainRetryTests {

    @Test("Try Again after a failed Keychain read loads the saved sign-in")
    func failedReadReloadsOnRetry() async throws {
        let backend = InspectableKeychainBackend()
        try await KeychainService.$backendBox.withValue(KeychainService.BackendBox(backend)) {
            try KeychainService.saveTwitchCredentialGrant(.init(
                accessToken: "access", refreshToken: "refresh",
                username: "wolfbot", userID: "42", channelID: "mrdemonwolf"))
            backend.failNextLoad(for: KeychainService.twitchCredentialGrantAccount)
            let viewModel = TwitchViewModel()

            await viewModel.loadSavedCredentials()
            let failure = try #require(viewModel.connectionError)
            #expect(failure.id == "twitch.keychainUnreadable")
            #expect(TwitchViewModel.retryTarget(for: failure) == .reloadCredentials)
            #expect(!viewModel.credentialsSaved)

            viewModel.performConnectionAction(.retry, for: failure, owner: .onboarding(UUID()))
            let loaded = await waitUntil(timeout: .seconds(3)) { viewModel.credentialsSaved }
            #expect(loaded)
            #expect(viewModel.connectionError == nil)
            #expect(viewModel.credentialsSaved)
            #expect(viewModel.botUsername == "wolfbot")
            #expect(viewModel.channelID == "mrdemonwolf")
        }
    }
}

/// The banner for a refused disconnect, and the reauthorization guard. One
/// helper picks the copy for join, leave, account switch, sign-out and the
/// menu bar, so these pin that choice per path. Holds the shared-state lock
/// because the reauth test binds its own Keychain backend.
@Suite("Twitch ViewModel refused teardown", .isolatedSharedTestState)
@MainActor
struct TwitchViewModelRefusedTeardownTests {

    /// A service holding one channel-point request that is still waiting in the
    /// queue, the temp directory its outbox lives in (the caller removes it),
    /// and the held intake item.
    private func makeServiceWithWaitingRequest() async throws -> (
        service: TwitchChatService, directory: URL, intake: TwitchRedemptionResolutionOutbox.Item
    ) {
        let directory = makeIsolatedTempDirectory(prefix: "twitch-refused-teardown")
        let outbox = TwitchRedemptionResolutionOutbox(fileURL: directory.appending(path: "outbox.json"))
        let service = TwitchChatService(redemptionResolutionOutbox: outbox)
        let intake = try outbox.enqueueIntake(
            broadcasterID: "broadcaster", rewardID: "reward", redemptionID: "waiting").item
        await service.holdRedemptionUntilPlayback(intake)
        return (service, directory, intake)
    }

    /// A view model whose sign-out always fails, after running `beforeFailing`
    /// on the service it was asked to leave.
    private func makeViewModelWithFailingLeave(
        beforeFailing: @escaping @MainActor @Sendable (TwitchChatService?) async -> Void = { _ in }
    ) -> TwitchViewModel {
        TwitchViewModel(
            cancelTokenValidationSchedule: {},
            restartTokenValidationSchedule: {},
            makeOAuthClient: { nil },
            leaveAccountService: { leaving, discardRecovery, refundWaitingRequests in
                #expect(!discardRecovery)
                #expect(refundWaitingRequests)
                await beforeFailing(leaving)
                return false
            })
    }

    @Test("Waiting requests pick the waiting banner for leave, channel switch and account switch")
    func waitingRequestsBannerForNonSignOutPaths() {
        for purpose in [TwitchViewModel.TeardownPurpose.leaveChannel, .channelSwitch, .accountSwitch] {
            let failure = TwitchViewModel.Failure.teardownRefused(purpose, hasWaitingRequests: true)
            #expect(failure.id == "twitch.waitingPaidRequests")
        }
    }

    @Test("Without waiting requests each path keeps its own disconnect banner")
    func disconnectBannerPerPath() {
        let failure = TwitchViewModel.Failure.self
        #expect(failure.teardownRefused(.leaveChannel, hasWaitingRequests: false).id == "twitch.disconnectFailed")
        #expect(failure.teardownRefused(.channelSwitch, hasWaitingRequests: false).id == "twitch.disconnectFailed")
        #expect(
            failure.teardownRefused(.accountSwitch, hasWaitingRequests: false).id
                == "twitch.accountSwitchDisconnectFailed")
        #expect(
            failure.teardownRefused(.signOut, hasWaitingRequests: false).id == "twitch.signOutDisconnectFailed")
    }

    @Test("Sign Out never tells the user to remove requests it refunds itself")
    func signOutWithWaitingRequestsIsARefundFailure() {
        let failure = TwitchViewModel.Failure.teardownRefused(.signOut, hasWaitingRequests: true)
        #expect(failure.id == "twitch.signOutRefundIncomplete")
        #expect(failure.resolvedActions.contains(.retry))
        #expect(TwitchViewModel.retryTarget(for: failure) == .signOut)
        // Sign-out copy must not send the user to the Request Queue first.
        #expect(!failure.message.contains("Request Queue"))
    }

    @Test("A sign-out that already refunded says so, and one that did not stays plain")
    func signOutCopyReflectsRefund() {
        let refunded = TwitchViewModel.Failure.teardownRefused(
            .signOut, hasWaitingRequests: false, refundedWaitingRequests: true)
        let untouched = TwitchViewModel.Failure.teardownRefused(.signOut, hasWaitingRequests: false)
        #expect(refunded.id == untouched.id)
        #expect(refunded.message.contains("already removed"))
        #expect(!untouched.message.contains("removed"))
        #expect(refunded.resolvedActions.contains(.retry))
    }

    @Test("A sign-out that stops before refunding keeps the requests and says so")
    func signOutStoppedBeforeRefundKeepsRequests() async throws {
        let (service, directory, _) = try await makeServiceWithWaitingRequest()
        defer { try? FileManager.default.removeItem(at: directory) }
        let viewModel = makeViewModelWithFailingLeave()
        viewModel.twitchService = service
        viewModel.credentialsSaved = true

        let signedOut = await viewModel.clearCredentials(refundWaitingRequests: true)

        #expect(!signedOut)
        let failure = try #require(viewModel.connectionError)
        #expect(failure.id == "twitch.signOutRefundIncomplete")
        #expect(failure.message.contains("before it could refund"))
        #expect(viewModel.showsSignedInCard)
        #expect(await service.hasWaitingChannelPointRequests())

        viewModel.performConnectionAction(.retry, for: failure, owner: .onboarding(UUID()))
        #expect(viewModel.connectionError == nil)
        #expect(viewModel.oAuthTask == nil)
        let retried = await waitUntil(timeout: .seconds(3)) { viewModel.connectionError?.id == failure.id }
        #expect(retried)
        #expect(viewModel.showsSignedInCard)
        #expect(await service.hasWaitingChannelPointRequests())
    }

    @Test("A sign-out that fails before refunding never claims a refund, even once the songs stop waiting")
    func failedSignOutWithoutRefundStepClaimsNoRefund() async throws {
        let (service, directory, intake) = try await makeServiceWithWaitingRequest()
        defer { try? FileManager.default.removeItem(at: directory) }
        // The leave aborts before its refund step, and the song stops waiting
        // meanwhile (it played or a mod removed it).
        let viewModel = makeViewModelWithFailingLeave { leaving in
            await leaving?.releasePlaybackHold(for: intake)
        }
        viewModel.twitchService = service

        let signedOut = await viewModel.clearCredentials(refundWaitingRequests: true)

        #expect(!signedOut)
        #expect(viewModel.connectionError?.id == "twitch.signOutDisconnectFailed")
        #expect(viewModel.connectionError?.message.contains("already removed") == false)
    }

    @Test("The waiting banner links to the paid-requests troubleshooting section")
    func waitingBannerDocsAnchor() {
        let failure = TwitchViewModel.Failure.waitingPaidRequests()
        #expect(failure.resolvedActions.contains(.openDocs(anchor: "twitch-paid-requests-waiting")))
        #expect(!failure.message.contains("sign-in"))
        #expect(
            TwitchViewModel.Failure.docsURL(anchor: "twitch-paid-requests-waiting")
                == "\(AppConstants.URLs.docs)/docs/troubleshooting#twitch-paid-requests-waiting")
    }

    @Test("refusedTeardownFailure reads the service's waiting requests")
    func refusedTeardownFailureReadsService() async throws {
        let (service, directory, _) = try await makeServiceWithWaitingRequest()
        defer { try? FileManager.default.removeItem(at: directory) }
        let waiting = await TwitchViewModel.refusedTeardownFailure(for: .leaveChannel, service: service)
        #expect(waiting.id == "twitch.waitingPaidRequests")

        let emptyDirectory = makeIsolatedTempDirectory(prefix: "twitch-refused-teardown-empty")
        defer { try? FileManager.default.removeItem(at: emptyDirectory) }
        let idle = TwitchChatService(
            redemptionResolutionOutbox: TwitchRedemptionResolutionOutbox(
                fileURL: emptyDirectory.appending(path: "outbox.json")))
        let notWaiting = await TwitchViewModel.refusedTeardownFailure(for: .leaveChannel, service: idle)
        #expect(notWaiting.id == "twitch.disconnectFailed")

        let noService = await TwitchViewModel.refusedTeardownFailure(for: .channelSwitch, service: nil)
        #expect(noService.id == "twitch.disconnectFailed")
    }

    @Test("Leave Channel with a waiting request explains why it stayed connected")
    func leaveChannelExplainsWaitingRequests() async throws {
        let (service, directory, _) = try await makeServiceWithWaitingRequest()
        defer { try? FileManager.default.removeItem(at: directory) }
        let viewModel = TwitchViewModel(cancelTokenValidationSchedule: {}, restartTokenValidationSchedule: {})
        viewModel.twitchService = service
        viewModel.channelConnected = true

        viewModel.leaveChannel()

        let shown = await waitUntil(timeout: .seconds(3)) { viewModel.connectionError != nil }
        #expect(shown)
        #expect(viewModel.connectionError?.id == "twitch.waitingPaidRequests")
        #expect(viewModel.channelConnected)
    }

    @Test("Reauthorizing without a Twitch service fails before requesting a device code")
    func reauthWithoutServiceFailsEarly() async throws {
        let backend = InspectableKeychainBackend()
        try KeychainService.$backendBox.withValue(KeychainService.BackendBox(backend)) {
            try KeychainService.saveTwitchCredentialGrant(.init(
                accessToken: "access", refreshToken: "refresh",
                username: "wolfbot", userID: "42", channelID: "mrdemonwolf"))
            let requests = ThreadSafeBox(0)
            let auth = TwitchDeviceAuth(
                clientID: "client",
                scopes: AppConstants.Twitch.allScopes,
                session: MockURLProtocol.makeSession { request in
                    requests.mutate { $0 += 1 }
                    return (MockURLProtocol.httpResponse(for: request, status: 200), Data("{}".utf8))
                })
            let viewModel = TwitchViewModel(
                cancelTokenValidationSchedule: {},
                restartTokenValidationSchedule: {},
                makeOAuthClient: { ("client", auth) },
                leaveAccountService: { _, _, _ in true })
            viewModel.reauthNeeded = true

            viewModel.startOAuth()

            #expect(viewModel.oAuthTask == nil)
            #expect(viewModel.connectionError?.id == "twitch.serviceUnavailable")
            #expect(viewModel.authState == .error("Twitch service isn't available."))
            #expect(requests.value == 0)
        }
    }
}
