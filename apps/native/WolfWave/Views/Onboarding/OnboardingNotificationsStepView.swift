//
//  OnboardingNotificationsStepView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-06-01.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit
import SwiftUI
import UserNotifications

/// Notifications step. Opens with an example song-change banner, asks for
/// notification authorization, then lets the user pick which alerts they
/// want. The per-alert toggles (song change, skip-vote started, skip-vote
/// passed) stay disabled until authorization is granted.
/// Split out from the Apple Music permission step so each screen has one job.
///
/// This is the one place onboarding asks for notification permission, and only
/// when the user clicks Allow notifications: nothing here prompts on appear. The alert
/// toggles write preferences only; `AppDelegate` and `NotificationService` read
/// them when an event happens.
struct OnboardingNotificationsStepView: View {

    // MARK: - Notification State

    /// Last authorization status read from `UNUserNotificationCenter`. Starts as
    /// `.notDetermined` until the first async read, and is re-read whenever the
    /// app becomes active (the user may have changed it in System Settings).
    @State private var notificationsStatus: UNAuthorizationStatus = .notDetermined

    // MARK: - Notification Preferences

    @AppStorage(AppConstants.UserDefaults.songChangeNotificationsEnabled)
    private var songChangeNotificationsEnabled = false

    @AppStorage(AppConstants.UserDefaults.skipVoteStartedNotificationsEnabled)
    private var skipVoteStartedNotificationsEnabled = false

    @AppStorage(AppConstants.UserDefaults.skipVotePassedNotificationsEnabled)
    private var skipVotePassedNotificationsEnabled = false

    // MARK: - Body

    var body: some View {
        OnboardingStepScaffold(
            title: "Get a heads-up",
            description: "Banners for new songs and chat skip votes. All off until you pick.",
            icon: {
                BrandTileGlyph.symbol("bell.badge.fill", tint: Color.red)
            },
            extras: {
                notificationsSection
            }
        )
        .task {
            await refreshNotificationStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refreshNotificationStatus() }
        }
    }

    // MARK: - Notifications Section

    /// The example banner, the permission row, and the alert group. The
    /// permission row is a button or a status line, never a switch, because macOS owns the
    /// answer: a switch that can't be turned off (or that opens System
    /// Settings) only looks like it does what it says.
    ///   - notDetermined → **Allow notifications** asks macOS
    ///   - authorized / provisional → "Notifications are on"
    ///   - denied → why, plus **Open System Settings**
    @ViewBuilder
    private var notificationsSection: some View {
        let isAuthorized = notificationsStatus == .authorized || notificationsStatus == .provisional

        VStack(alignment: .leading, spacing: DSSpace.s4) {
            example

            permissionRow(isAuthorized: isAuthorized)

            // Locked, not hidden, until allowed: a user who skips the
            // permission still reads what they could turn on later. Only the
            // switches (system disabled look) and icon tiles (OnboardingToggleCard
            // reads `isEnabled`) dim; the titles and subtitles keep full contrast.
            alertGroup
                .disabled(!isAuthorized)
        }
        .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: notificationsStatus)
    }

    /// The song-change banner macOS would show for the made-up sample song,
    /// built from the same content `NotificationService` posts.
    private var example: some View {
        OnboardingPreviewFrame(
            accessibilityLabel: OnboardingSample.Label.alerts,
            accessibilityIdentifier: "onboarding.preview.alerts"
        ) {
            OnboardingAlertPreview(content: OnboardingSample.alertContent)
        }
        // The frame hugs the banner, so the Example badge sits on the
        // banner's own edge instead of floating past its corner.
        .frame(maxWidth: OnboardingAlertPreview.maxWidth)
        .frame(maxWidth: .infinity)
    }

    /// The permission control for the current status.
    @ViewBuilder
    private func permissionRow(isAuthorized: Bool) -> some View {
        if isAuthorized {
            HStack(spacing: DSSpace.s2) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DSColor.success)
                    .accessibilityHidden(true)
                Text("Notifications are on. Pick what's worth a banner.")
                    .font(.system(size: DSFont.Size.base, weight: .medium))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("onboardingNotificationsStatus")
        } else if notificationsStatus == .denied {
            HStack(spacing: DSSpace.s3) {
                Text("Notifications are off for WolfWave in System Settings.")
                    .font(.system(size: DSFont.Size.base))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DSSpace.s2)
                Button("Open System Settings", action: openNotificationsSettings)
                    .buttonStyle(.bordered)
                    .pointerCursor()
                    .accessibilityIdentifier("onboardingNotificationsOpenSettings")
            }
        } else {
            // A one-time macOS prompt, like the Apple Music grant. The caption
            // moved into the hint so the example banner has the room; the step
            // description already says every alert starts off.
            PillButton(
                // WolfWave's own brand blue (white label 5.6:1): this grant is
                // for WolfWave itself, not a partner service.
                background: AnyShapeStyle(DSColor.brand600),
                action: requestNotificationAuthorization,
                label: { Text("Allow notifications") }
            )
            .accessibilityLabel("Allow notifications")
            .accessibilityHint("macOS asks once.")
            .accessibilityIdentifier("onboardingNotificationsToggle")
            .frame(maxWidth: .infinity)
        }
    }

    /// The per-alert toggles, rendered as compact chrome-free rows stacked
    /// inside one bordered card with text-aligned dividers between them.
    ///
    /// Before notifications are allowed the rows are disabled but not dimmed as a
    /// whole: only each switch and icon tile fades, so the titles and subtitles
    /// stay readable and a user who skips the permission still sees what they
    /// could turn on later.
    @ViewBuilder
    private var alertGroup: some View {
        VStack(spacing: 0) {
            OnboardingToggleCard(
                icon: "music.note",
                iconColor: .pink,
                title: "Song changes",
                subtitle: "Each time the track changes.",
                isOn: $songChangeNotificationsEnabled,
                accessibilityLabel: "Song change notifications",
                accessibilityIdentifier: "onboardingSongChangeNotificationsToggle",
                showsCardBackground: false,
                density: .compact
            )

            rowDivider

            OnboardingToggleCard(
                icon: "hand.raised.fill",
                iconColor: .orange,
                title: "Skip vote started",
                subtitle: "When chat starts a vote to skip.",
                isOn: $skipVoteStartedNotificationsEnabled,
                accessibilityLabel: "Skip vote started notifications",
                accessibilityIdentifier: "onboardingSkipVoteStartedNotificationsToggle",
                showsCardBackground: false,
                density: .compact
            )

            rowDivider

            OnboardingToggleCard(
                icon: "checkmark.seal.fill",
                iconColor: .green,
                title: "Skip vote passed",
                subtitle: "When a skip vote wins.",
                isOn: $skipVotePassedNotificationsEnabled,
                accessibilityLabel: "Skip vote passed notifications",
                accessibilityIdentifier: "onboardingSkipVotePassedNotificationsToggle",
                showsCardBackground: false,
                density: .compact
            )
        }
        .subtleCardShell(cornerRadius: DSRadius.lg2)
    }

    /// Hairline between grouped rows, inset to start under the row title so it
    /// clears the icon tile (the standard grouped-list look).
    private var rowDivider: some View {
        Divider()
            .padding(
                .leading,
                AppConstants.OnboardingUI.iconTileSize + OnboardingToggleCard.contentPadding + DSSpace.s4
            )
    }

    // MARK: - Notification Actions

    /// Queries the current notification authorization status and updates the
    /// view state on the main actor.
    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        await MainActor.run {
            notificationsStatus = settings.authorizationStatus
        }
    }

    /// Requests notification authorization (`.alert`, `.sound`, `.badge`) and
    /// refreshes the view state with whatever decision the user makes.
    ///
    /// A thrown error is ignored on purpose: the status re-read that follows is
    /// what decides the UI, whatever the request returned.
    private func requestNotificationAuthorization() {
        Task {
            _ = try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            await MainActor.run {
                notificationsStatus = settings.authorizationStatus
            }
        }
    }

    /// Opens System Settings → Notifications. macOS 13+ deep-link.
    private func openNotificationsSettings() {
        ExternalLink.open(AppConstants.URLs.systemNotificationSettings)
    }
}

// MARK: - Preview

#Preview("Light") {
    OnboardingNotificationsStepView()
        .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.stepAreaHeight)
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    OnboardingNotificationsStepView()
        .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.stepAreaHeight)
        .preferredColorScheme(.dark)
}
