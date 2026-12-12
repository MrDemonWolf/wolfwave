//
//  TwitchViewModel+CredentialLoading.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-10-26.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

extension TwitchViewModel {
    /// Loads saved credentials from macOS Keychain.
    ///
    /// Also loads the reauth needed flag and sets up notification observers for auth state changes.
    /// The credential read happens only once per instance (so a second surface can't overwrite a
    /// live channel draft); a Keychain read error keeps the current UI values, surfaces
    /// `Failure.keychainUnreadable()`, and leaves the load eligible to run again.
    func loadSavedCredentials() async {
        guard !hasLoadedSavedCredentials, !isLoadingSavedCredentials else { return }
        isLoadingSavedCredentials = true
        defer { isLoadingSavedCredentials = false }
        let generation = oauthGeneration
        do {
            let grant = try await Self.readSavedCredentialGrant()
            guard !Task.isCancelled, oauthGeneration == generation else { return }
            botUsername = grant.username ?? ""
            oauthToken = grant.accessToken ?? ""
            channelID = grant.channelID ?? ""
            credentialsSaved = grant.accessToken?.isEmpty == false
            hasLoadedSavedCredentials = true
        } catch {
            guard !Task.isCancelled, oauthGeneration == generation else { return }
            // A Keychain outage is not proof that the account disappeared. Keep
            // the last coherent UI snapshot and let the user retry the read.
            Log.error(
                "TwitchViewModel: Could not read saved Twitch credentials - "
                    + error.localizedDescription,
                category: .twitch
            )
            if connectionError == nil {
                connectionError = Failure.keychainUnreadable()
            }
        }

        // Load reauth needed flag from UserDefaults
        reauthNeeded = Preferences.twitchReauthNeeded

        // Idempotent: only register observers once across repeated calls.
        // Notifications already arrive on `.main` (queue: .main), so we can mutate
        // @MainActor state directly via `MainActor.assumeIsolated`, no Task hop.
        if reauthObserver == nil {
            reauthObserver = NotificationCenter.default.addObserver(
                forName: Notification.Name.twitchReauthNeededChanged,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.reauthNeeded = Preferences.twitchReauthNeeded
                }
            }
        }

        if connectionObserver == nil {
            connectionObserver = NotificationCenter.default.addObserver(
                forName: TwitchChatService.connectionStateChanged,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let isConnected = note.isConnectedFlag
                let errorMessage = note.errorMessage
                MainActor.assumeIsolated {
                    self?.handleTwitchConnectionState(
                        isConnected: isConnected, errorMessage: errorMessage)
                }
            }
        }
    }

    @concurrent
    private static func readSavedCredentialGrant() async throws -> KeychainService.TwitchCredentialGrant {
        try KeychainService.loadTwitchCredentialGrantChecked()
    }
}

// MARK: - Reauthorization Target

extension TwitchViewModel {
    /// The saved grant a reauthorization replaces, seen two ways.
    struct ReauthorizationTarget: Sendable {
        /// The grant captured when reauthorization began: the token the live
        /// service still holds (for adoption) and the user the new grant must
        /// belong to.
        let snapshot: TwitchCredentialStore.AccessSnapshot
        /// What the Keychain holds once the refresher was invalidated: the
        /// compare-and-swap expectation the new grant commits against.
        let stored: TwitchCredentialStore.AccessExpectation
    }

    /// Supersedes any refresh owned by the prior session, then captures what a
    /// reauthorization must commit against.
    ///
    /// `TwitchTokenRefresher.invalidateSession()` can commit a held refresh
    /// rotation for the same account, which swaps the stored access token
    /// without advancing the revision. Re-reading the store afterwards keeps
    /// that swap from failing the reauth commit after the user finished the
    /// whole device flow. A changed revision or user keeps the original
    /// expectation, so the commit still refuses a cleared or replaced account.
    ///
    /// - Parameter reauthorization: The grant captured when reauthorization
    ///   began, or `nil` for a new-account sign-in.
    /// - Returns: The commit target, or `nil` when `reauthorization` is `nil`.
    func invalidateRefreshSession(
        reauthorizing reauthorization: TwitchCredentialStore.AccessSnapshot?
    ) async -> ReauthorizationTarget? {
        await TwitchTokenRefresher.invalidateSession()
        guard let reauthorization else { return nil }
        guard let current = TwitchCredentialStore.shared.accessSnapshot(),
              current.revision == reauthorization.revision,
              current.userID == reauthorization.userID else {
            return ReauthorizationTarget(
                snapshot: reauthorization, stored: reauthorization.accessExpectation)
        }
        return ReauthorizationTarget(snapshot: reauthorization, stored: current.accessExpectation)
    }
}
