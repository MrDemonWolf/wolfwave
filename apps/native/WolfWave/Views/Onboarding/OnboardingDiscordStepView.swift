//
//  OnboardingDiscordStepView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-02-13.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit
import SwiftUI

/// Discord Rich Presence step: an example of what friends see, one switch,
/// whether Discord is open right now, and (once on) the profile buttons one
/// tap away.
///
/// The example stays up while the switch is off: it shows the result, not a
/// connection, and its Example badge keeps it from reading as live.
struct OnboardingDiscordStepView: View {

    // MARK: - Properties

    /// The `discordPresenceEnabled` preference, owned by `OnboardingView`.
    @Binding var presenceEnabled: Bool

    /// The two profile buttons, both on by default. One switch here covers
    /// both; Settings → Discord splits them.
    @AppStorage(AppConstants.UserDefaults.discordButtonsEnabled)
    private var buttonsEnabled = AppConstants.UserDefaults.Defaults.discordButtonsEnabled

    /// Whether a Discord app (stable, PTB, or Canary) is running. Re-read when
    /// WolfWave becomes active, since the usual fix is "open Discord, come back".
    @State private var discordRunning = Self.isDiscordRunning()

    // MARK: - Body

    var body: some View {
        OnboardingStepScaffold(
            title: "Show your music on Discord",
            description: "Friends see the song, artist, and cover art under your name.",
            icon: {
                BrandTile(
                    background: AnyShapeStyle(AppConstants.Brand.discord),
                    glowColor: AppConstants.Brand.discord,
                    glyph: BrandTileGlyph.asset("DiscordLogo")
                )
            },
            extras: {
                VStack(spacing: DSSpace.s4) {
                    example

                    ToggleSettingRow(
                        title: "Show on Discord",
                        subtitle: presenceEnabled ? "On. Updates when the song changes." : "Off. Turn it on any time.",
                        isOn: $presenceEnabled,
                        controlSize: .regular,
                        accessibilityLabel: "Show on Discord",
                        accessibilityIdentifier: "onboardingDiscordToggle",
                        // The binding only stores the preference; this post is what
                        // tells AppDelegate to start or stop Discord Rich Presence now.
                        onChange: { newValue in
                            NotificationCenter.default.postEnabled(.discordPresenceChanged, enabled: newValue)
                        }
                    )
                    .onboardingTintedToggleShell(
                        isOn: presenceEnabled,
                        tint: AppConstants.Brand.discord,
                        fillOpacity: 0.10,
                        glowOpacity: 0.18,
                        glowRadius: 18,
                        glowYOffset: 6
                    )

                    if presenceEnabled {
                        buttonsRow
                            .transition(.opacity)
                    }

                    discordStatus
                }
                .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: presenceEnabled)
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            discordRunning = Self.isDiscordRunning()
        }
    }

    // MARK: - Subviews

    /// What friends see under the user's name, filled with the made-up sample
    /// song. Compact, and without the Listen buttons, so the step fits with
    /// the switch on; the Listen buttons row below explains them. No artwork
    /// URL, so it falls back to the Apple Music tile like the real presence.
    private var example: some View {
        OnboardingPreviewFrame(
            accessibilityLabel: OnboardingSample.Label.discord,
            accessibilityIdentifier: "onboarding.preview.discord"
        ) {
            DiscordPreviewCard(
                mode: .playing,
                density: .compact,
                trackTitle: OnboardingSample.title,
                artist: OnboardingSample.artist,
                album: OnboardingSample.album,
                artworkURL: nil,
                button1: nil,
                button2: nil
            )
        }
    }

    /// The profile buttons, on by default, with a one-tap switch.
    private var buttonsRow: some View {
        ToggleSettingRow(
            title: "Listen buttons",
            subtitle: "\"Listen on Apple Music\" and a link for any other music app.",
            isOn: $buttonsEnabled,
            accessibilityLabel: "Listen buttons on your Discord profile",
            accessibilityIdentifier: "onboardingDiscordButtonsToggle"
        )
        .padding(.horizontal, OnboardingToggleCard.contentPadding)
    }

    /// Whether Discord is open, so "nothing shows up" has an obvious reason.
    ///
    /// While the switch is off nothing is wrong yet, so the line carries a
    /// neutral info glyph. Once on, it turns green (Discord open) or amber
    /// (on, but Discord closed). The text is the same either way.
    private var discordStatus: some View {
        HStack(spacing: DSSpace.s1h) {
            Image(systemName: statusGlyph.symbol)
                .foregroundStyle(statusGlyph.tint)
                .accessibilityHidden(true)
            Text(discordRunning ? "Discord is open." : "Open the Discord app on this Mac. WolfWave finds it.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: DSFont.Size.sm))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, OnboardingToggleCard.contentPadding)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("onboardingDiscordStatus")
    }

    // MARK: - Helpers

    /// The status line's glyph and tint: neutral info while presence is off,
    /// then success or warning by whether Discord is running.
    private var statusGlyph: (symbol: String, tint: Color) {
        guard presenceEnabled else { return ("info.circle.fill", DSColor.neutral) }
        return discordRunning
            ? ("checkmark.circle.fill", DSColor.success)
            : ("exclamationmark.circle.fill", DSColor.warning)
    }

    /// `true` when any Discord build is running. Reads the running-apps list
    /// only, so it never launches Discord.
    private static func isDiscordRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { app in
            app.bundleIdentifier.map(DiscordRPCService.discordBundleIDs.contains) ?? false
        }
    }
}

// MARK: - Preview

#Preview("Off, light") {
    OnboardingDiscordStepView(presenceEnabled: .constant(false))
        .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.stepAreaHeight)
        .preferredColorScheme(.light)
}

#Preview("On, dark") {
    OnboardingDiscordStepView(presenceEnabled: .constant(true))
        .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.stepAreaHeight)
        .preferredColorScheme(.dark)
}
