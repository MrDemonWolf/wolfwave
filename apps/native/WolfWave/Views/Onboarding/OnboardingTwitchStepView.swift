//
//  OnboardingTwitchStepView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-02-06.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// Twitch connection step with branded tile, pill CTA, and reused `DeviceCodeView`
/// for the OAuth Device Code flow. Optional, can be skipped from the nav bar.
///
/// While signed out it opens with an example chat exchange: a viewer types
/// `!song` and the channel replies with the exact wording the app sends. The
/// example steps aside once sign-in starts, an error shows, or the account
/// card is up, so those states get the room. It stays up while a saved
/// sign-in loads, so a first visit never shifts when that check finishes.
/// With the `!song` switch off it dims and says so, since chat would get no
/// reply.
///
/// All auth and join state lives in the shared `TwitchViewModel`; this view
/// only picks a layout per `integrationState` and forwards button presses.
/// Signing in is two steps: authorize the account, then join a channel.
/// Return in the channel field submits Join, which is why `OnboardingView`
/// drops its Return shortcut for Next on this step.
struct OnboardingTwitchStepView: View {

    // MARK: - Properties

    /// The app-wide Twitch view model (`TwitchViewModel.shared` in production).
    @Bindable var twitchViewModel: TwitchViewModel
    /// Stable owner supplied by the containing Onboarding presentation.
    let oauthOwner: TwitchViewModel.OAuthPresentationOwner

    @State private var showingSignOutConfirmation = false

    /// `!song`. Unset reads as off; a fresh install was given `true` at launch.
    @AppStorage(AppConstants.UserDefaults.currentSongCommandEnabled)
    private var currentSongCommandEnabled = AppConstants.UserDefaults.Defaults.currentSongCommandEnabled

    /// `!last`. Same rule as `!song`.
    @AppStorage(AppConstants.UserDefaults.lastSongCommandEnabled)
    private var lastSongCommandEnabled = AppConstants.UserDefaults.Defaults.lastSongCommandEnabled

    // MARK: - Body

    var body: some View {
        OnboardingStepScaffold(
            title: "Answer !song in your Twitch chat",
            description: "Viewers type !song and WolfWave replies with what's playing.",
            icon: {
                BrandTile(
                    background: AnyShapeStyle(AppConstants.Brand.twitch),
                    glowColor: AppConstants.Brand.twitch,
                    glyph: BrandTileGlyph.asset("TwitchLogo")
                )
            },
            extras: {
                VStack(spacing: DSSpace.s4) {
                    if showsExample {
                        example
                            .transition(.opacity)
                    }

                    if twitchViewModel.isLoadingSavedCredentials {
                        loadingContent
                    } else if isAuthorizing {
                        authorizingContent
                    } else {
                        if let error = twitchViewModel.connectionError {
                            ErrorCallout(error: error) { action in
                                twitchViewModel.performConnectionAction(action, for: error, owner: oauthOwner)
                            }
                        }
                        if twitchViewModel.showsSignedInCard {
                            connectedContent
                        } else {
                            notConnectedContent
                        }
                    }

                    // Hidden while the device code is up, so that screen has
                    // one job: finish signing in.
                    if !isAuthorizing {
                        commandsRow
                    }
                }
                .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: stateKey)
                .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: showsExample)
            }
        )
        // Load any stored sign-in (so a returning user lands on Connected), and
        // attach the running chat service if the view model has none yet, so
        // Join can actually connect.
        .task {
            await twitchViewModel.loadSavedCredentials()
            if twitchViewModel.twitchService == nil {
                if let appDelegate = AppDelegate.shared {
                    twitchViewModel.twitchService = appDelegate.twitchService
                }
            }
            prefillChannelIfNeeded()
        }
        .onChange(of: twitchViewModel.botUsername) { _, _ in
            prefillChannelIfNeeded()
        }
    }

    // MARK: - Example

    /// A viewer's `!song` and the threaded reply, from the made-up sample
    /// song and the placeholder channel, never the user's real account.
    ///
    /// With `!song` off the exchange dims and a note says chat gets no reply,
    /// so the example never shows a reply the app will not send. It keeps its
    /// height either way, so flipping the switch never moves the switch.
    private var example: some View {
        OnboardingPreviewFrame(
            accessibilityLabel: currentSongCommandEnabled
                ? OnboardingSample.Label.twitch
                : OnboardingSample.Label.twitchCommandOff,
            accessibilityIdentifier: "onboarding.preview.twitch"
        ) {
            OnboardingChatPreview()
                .opacity(currentSongCommandEnabled ? 1 : 0.35)
                .overlay {
                    if !currentSongCommandEnabled {
                        commandOffNote
                            .transition(.opacity)
                    }
                }
                .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: currentSongCommandEnabled)
        }
    }

    /// "Turn on !song below to reply", in a window-colored capsule so it
    /// reads over the dimmed exchange in Light and Dark.
    private var commandOffNote: some View {
        Text("Turn on !song below to reply")
            .font(.system(size: DSFont.Size.sm, weight: .semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, DSSpace.s3)
            .padding(.vertical, DSSpace.s1)
            .background(Capsule().fill(Color(nsColor: .windowBackgroundColor)))
            .overlay(Capsule().stroke(Color.primary.opacity(0.14), lineWidth: 1))
    }

    // MARK: - States

    /// A saved sign-in is loading: the loading row in the Connect pill's
    /// place, holding the pill's height so nothing moves when the check ends
    /// on a first visit.
    private var loadingContent: some View {
        notConnectedContent
            .hidden()
            .accessibilityHidden(true)
            .overlay {
                LoadingRow(text: "Loading Twitch account…")
            }
    }

    /// Signed out: the Connect pill that starts the device-code flow.
    private var notConnectedContent: some View {
        VStack(spacing: DSSpace.s3) {
            PillButton(
                background: AnyShapeStyle(AppConstants.Brand.twitch),
                action: {
                    twitchViewModel.startOAuth(owner: oauthOwner)
                },
                label: {
                    HStack(spacing: 8) {
                        Image("TwitchLogo")
                            .renderingMode(.template)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 14, height: 14)
                            .foregroundStyle(.white)
                        Text("Connect with Twitch")
                    }
                }
            )
            .accessibilityLabel("Connect with Twitch")
            .accessibilityHint("Opens Twitch in your browser to authorize WolfWave")

            Text("Opens Twitch in your browser. Takes about 10 seconds.")
                .font(.system(size: DSFont.Size.sm))
                .foregroundStyle(.secondary)
        }
    }

    /// Device-code flow in progress: the code card (once Twitch has issued one),
    /// a waiting row, and Cancel. Cancel only stops a flow this window owns.
    private var authorizingContent: some View {
        VStack(spacing: 12) {
            if case .waitingForAuth(let code, let uri) = twitchViewModel.authState {
                DeviceCodeView(
                    userCode: code,
                    verificationURI: uri,
                    onCopy: {
                        twitchViewModel.progressMessage = "Code copied"
                    },
                    expiresAt: twitchViewModel.deviceCodeExpiresAt,
                    onRequestNewCode: {
                        twitchViewModel.startOAuth(owner: oauthOwner)
                    }
                )
            }

            HStack(spacing: 12) {
                LoadingRow(text: "Waiting for Twitch\u{2026}")

                Spacer()

                Button("Cancel") {
                    twitchViewModel.requestOAuthCancellation(ifOwnedBy: oauthOwner)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointerCursor()
                .accessibilityLabel("Cancel authorization")
            }
        }
    }

    /// Signed in: the account card, then the channel card.
    private var connectedContent: some View {
        VStack(spacing: DSSpace.s4) {
            accountCard
            channelCard
        }
    }

    /// The "Connected as @bot" identity card with a Sign Out action.
    /// Sign Out clears the stored Twitch credentials, so it is disabled while an
    /// account teardown is already running.
    private var accountCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(DSColor.success)
                    .frame(width: 36, height: 36)
                    .shadow(color: DSColor.success.opacity(0.40), radius: 8, x: 0, y: 4)

                Image(systemName: "checkmark")
                    .font(.system(size: DSFont.Size.lg, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Connected")
                    .sectionEyebrow()

                Text("@\(twitchViewModel.botUsername)")
                    .font(.system(size: DSFont.Size.base, weight: .semibold))
            }

            Spacer()

            Button("Sign Out") { showingSignOutConfirmation = true }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .pointerCursor()
            .disabled(twitchViewModel.isAccountTeardownInProgress)
        }
        .padding(DSSpace.s5)
        .cardStyleUnpadded()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Twitch connected as \(twitchViewModel.botUsername).")
        .confirmationDialog(
            "Sign out of Twitch?", isPresented: $showingSignOutConfirmation,
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) {
                Task { @MainActor in
                    await twitchViewModel.clearCredentials(refundWaitingRequests: true)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Waiting channel-point requests will be refunded. Chat commands will stop.")
        }
    }

    /// Channel name field + Join button so the bot actually joins a chat.
    /// Once joined, collapses to a green "In #channel" confirmation row.
    @ViewBuilder
    private var channelCard: some View {
        VStack(alignment: .leading, spacing: DSSpace.s3) {
            if twitchViewModel.channelConnected {
                HStack(spacing: DSSpace.s2) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(DSColor.success)
                        .font(.system(size: DSFont.Size.md))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("In your chat")
                            .sectionEyebrow()
                        Text("#\(twitchViewModel.channelID)")
                            .font(.system(size: DSFont.Size.base, weight: .semibold))
                    }
                    Spacer()
                    Button("Change") {
                        twitchViewModel.leaveChannel()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointerCursor()
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("WolfWave is in channel \(twitchViewModel.channelID).")
            } else {
                Text("Which channel should WolfWave join?")
                    .sectionEyebrow()

                HStack(spacing: DSSpace.s2) {
                    TextField("yourchannel", text: $twitchViewModel.channelID)
                        .font(.system(size: DSFont.Size.base))
                        .textFieldStyle(.roundedBorder)
                        .disabled(twitchViewModel.isConnecting)
                        .accessibilityLabel("Twitch channel name")
                        .accessibilityHint("Enter the channel WolfWave should join")
                        .onSubmit(joinChannelIfPossible)
                        // Twitch logins are lowercase with no surrounding whitespace,
                        // so normalize as the user types. Only a change in the
                        // normalized value marks the draft as edited; rewriting the
                        // field itself re-enters this handler as a no-op.
                        .onChange(of: twitchViewModel.channelID) { oldValue, newValue in
                            let sanitized = newValue.lowercased()
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            if sanitized != newValue {
                                twitchViewModel.channelID = sanitized
                            }
                            if oldValue.lowercased()
                                .trimmingCharacters(in: .whitespacesAndNewlines) != sanitized {
                                twitchViewModel.channelDraftChanged()
                            }
                        }

                    Button(action: joinChannelIfPossible) {
                        if twitchViewModel.isConnecting {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .controlSize(.small)
                        } else {
                            Text("Join")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .pointerCursor()
                    .disabled(joinDisabled)
                }

                // Failures and their actions appear once, above the account.
                if twitchViewModel.channelValidationState == .validating {
                    FieldValidationRow(state: .validating("Checking the channel…"))
                }
            }
        }
        .padding(DSSpace.s5)
        .cardStyleUnpadded()
    }

    // MARK: - Chat Commands

    /// The two song commands side by side, on for a fresh install
    /// (`FreshInstallDefaults`), each one tap to turn off. Cooldowns and the
    /// rest live in Settings → Twitch.
    private var commandsRow: some View {
        VStack(alignment: .leading, spacing: DSSpace.s2) {
            HStack(spacing: DSSpace.s3) {
                commandCard(
                    title: "!song",
                    subtitle: "Current song",
                    isOn: $currentSongCommandEnabled,
                    accessibilityLabel: "!song command",
                    accessibilityIdentifier: "onboardingSongCommandToggle"
                )
                commandCard(
                    title: "!last",
                    subtitle: "Previous song",
                    isOn: $lastSongCommandEnabled,
                    accessibilityLabel: "!last command",
                    accessibilityIdentifier: "onboardingLastSongCommandToggle"
                )
            }

            HintRow("Each one runs at most once every \(Self.cooldownSeconds) seconds. More in Settings → Twitch.")
        }
    }

    /// One command switch in its own small card, half the row wide.
    ///
    /// - Parameters:
    ///   - title: The command, as viewers type it.
    ///   - subtitle: What it replies with, in two words.
    ///   - isOn: The command's enabled preference.
    ///   - accessibilityLabel: What VoiceOver reads for the switch.
    ///   - accessibilityIdentifier: UI-test handle for the switch.
    private func commandCard(
        title: String,
        subtitle: String,
        isOn: Binding<Bool>,
        accessibilityLabel: String,
        accessibilityIdentifier: String
    ) -> some View {
        ToggleSettingRow(
            title: title,
            subtitle: subtitle,
            isOn: isOn,
            controlSize: .small,
            accessibilityLabel: accessibilityLabel,
            accessibilityIdentifier: accessibilityIdentifier
        )
        .padding(.horizontal, DSSpace.s5)
        .padding(.vertical, DSSpace.s4)
        .frame(maxWidth: .infinity)
        .subtleCardShell(cornerRadius: DSRadius.lg2)
    }

    // MARK: - Helpers

    /// The default command cooldown, in whole seconds, for the hint line.
    private static let cooldownSeconds = Int(AppConstants.UserDefaults.Defaults.commandCooldown)

    /// Whether the example chat shows: while signed out or still loading a
    /// saved sign-in (no device code, no error, no account card). Loading
    /// counts so a first visit opens with the example already in place.
    private var showsExample: Bool {
        !isAuthorizing
            && !twitchViewModel.showsSignedInCard
            && twitchViewModel.connectionError == nil
    }

    /// `true` while the device-code flow is on screen.
    private var isAuthorizing: Bool {
        if case .authorizing = twitchViewModel.integrationState { return true }
        return false
    }

    /// Whether the Join button should be disabled (empty channel or busy).
    private var joinDisabled: Bool {
        twitchViewModel.isConnecting
            || twitchViewModel.channelID
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Joins the typed channel if it's non-empty and no join is in flight.
    /// Shared by the Join button and Return in the field.
    private func joinChannelIfPossible() {
        guard !joinDisabled else { return }
        twitchViewModel.joinChannel()
    }

    /// Seeds the channel field with the bot's own login as a sensible default,
    /// so a streamer using one account just clicks Join. Only fills when empty.
    private func prefillChannelIfNeeded() {
        guard twitchViewModel.channelID
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !twitchViewModel.botUsername.isEmpty
        else { return }
        twitchViewModel.channelID = twitchViewModel.botUsername
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        twitchViewModel.channelDraftChanged()
    }

    /// A stable integer per `integrationState` case, ignoring associated values,
    /// so the content animates only when the case changes (not when an error
    /// message's text changes).
    private var stateKey: Int {
        switch twitchViewModel.integrationState {
        case .notConnected: return 0
        case .authorizing: return 1
        case .connected: return 2
        case .error: return 3
        }
    }
}

// MARK: - Previews

#Preview("Not connected, light") {
    OnboardingTwitchStepView(
        twitchViewModel: TwitchViewModel(),
        oauthOwner: .onboarding(UUID())
    )
        .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.stepAreaHeight)
        .preferredColorScheme(.light)
}

#Preview("Not connected, dark") {
    OnboardingTwitchStepView(
        twitchViewModel: TwitchViewModel(),
        oauthOwner: .onboarding(UUID())
    )
        .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.stepAreaHeight)
        .preferredColorScheme(.dark)
}
