//
//  OnboardingOBSWidgetStepView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-02-20.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// OBS overlay step. One toggle drives both the WebSocket feed and the widget
/// HTTP server so streamers see a single, useful Browser Source URL instead of
/// chaining two switches. Advanced users can split them later in Settings.
///
/// It opens with an example of the overlay: the real `widget.html` renderer
/// (Default theme, Horizontal layout) playing the made-up sample song.
struct OnboardingOBSWidgetStepView: View {

    // MARK: - Properties

    /// The `websocketEnabled` preference, owned by `OnboardingView`.
    @Binding var websocketEnabled: Bool

    /// When on, the URL is masked and Copy is disabled (on-camera safety).
    @AppStorage(AppConstants.UserDefaults.streamerModeEnabled)
    private var streamerMode = false

    @AppStorage(AppConstants.UserDefaults.widgetHTTPEnabled)
    private var widgetHTTPEnabled = false

    /// Widget HTTP port as stored. Read through `@AppStorage` so the URL
    /// updates live; resolved below exactly as the server resolves it.
    @AppStorage(AppConstants.UserDefaults.widgetPort)
    private var storedWidgetPort: Int = Int(AppConstants.WebSocketServer.widgetDefaultPort)

    /// WebSocket port as stored, so a custom port reaches the URL as `port=`.
    @AppStorage(AppConstants.UserDefaults.websocketServerPort)
    private var storedWebSocketPort: Int = Int(AppConstants.WebSocketServer.defaultPort)

    /// Loopback Browser Source URL for the widget. Carries no token: the widget
    /// server injects the overlay token itself for loopback requests. Both
    /// ports go through `Preferences.resolvePort`, the same fallback and
    /// clamping the servers bind with, so the URL always names the ports they
    /// listen on.
    private var overlayURL: String {
        WidgetLink.url(
            host: "localhost",
            widgetPort: Preferences.resolvePort(
                storedWidgetPort,
                default: AppConstants.WebSocketServer.widgetDefaultPort),
            webSocketPort: Preferences.resolvePort(
                storedWebSocketPort,
                default: AppConstants.WebSocketServer.defaultPort))
    }

    /// Combined state. The step treats the two servers as one user-facing feature,
    /// so it reads as off unless both are on (for example after a user turned
    /// only one on in Settings).
    private var overlayEnabled: Bool {
        websocketEnabled && widgetHTTPEnabled
    }

    // MARK: - Body

    var body: some View {
        OnboardingStepScaffold(
            title: "Show your song on stream",
            description: "Turn it on and paste one link into OBS.",
            icon: {
                BrandTile(
                    background: AnyShapeStyle(
                        LinearGradient(
                            colors: [AppConstants.Brand.obsGradientStart, AppConstants.Brand.obsGradientEnd],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    ),
                    glowColor: Color.black,
                    glyph: BrandTileGlyph.asset("OBSLogo")
                )
                // OBS's near-black tile melts into a dark window; a faint
                // edge keeps its shape readable in both appearances.
                .overlay(
                    RoundedRectangle(cornerRadius: DSDimension.Onboarding.brandTileRadius)
                        .stroke(Color.primary.opacity(0.18), lineWidth: 1)
                )
            },
            extras: {
                VStack(spacing: DSSpace.s4) {
                    example
                    VStack(spacing: DSSpace.s3) {
                        overlayToggleCard
                        urlReveal
                    }
                }
                .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: overlayEnabled)
            }
        )
    }

    // MARK: - Example

    /// The overlay card as OBS shows it, with the default look and the sample
    /// song. Settings-only header copy is off; the stage fits one Horizontal card.
    /// The web view takes no mouse events, so the example cannot be scrolled,
    /// selected, or reloaded.
    private var example: some View {
        OnboardingPreviewFrame(
            accessibilityLabel: OnboardingSample.Label.overlay,
            accessibilityIdentifier: "onboarding.preview.overlay"
        ) {
            WidgetAppearancePreview(
                config: .defaults,
                showsHeader: false,
                demoTrack: OnboardingSample.widgetTrack,
                stageHeightOverride: WidgetAppearancePreview.stageHeight(
                    fitting: AppConstants.Widget.Defaults.layout
                ),
                isInteractive: false
            )
        }
    }

    // MARK: - Toggle Card

    /// The single Stream Widgets switch, wrapped in the accent-tinted shell.
    private var overlayToggleCard: some View {
        ToggleSettingRow(
            title: "Stream overlay",
            subtitle: overlayEnabled ? "On. Copy the link below." : "A now-playing card for OBS or any streaming app.",
            isOn: Binding(
                get: { overlayEnabled },
                set: { setOverlayEnabled($0) }
            ),
            controlSize: .regular,
            accessibilityLabel: "Stream overlay",
            accessibilityIdentifier: "onboardingOverlayToggle"
        )
        .onboardingTintedToggleShell(
            isOn: overlayEnabled,
            tint: .accentColor,
            fillOpacity: 0.08,
            glowOpacity: 0.16,
            glowRadius: 16,
            glowYOffset: 4
        )
    }

    // MARK: - URL Reveal

    /// Browser Source URL with Copy, shown only while the overlay is on. Slides in
    /// from the top when it appears. No label or outer card: the switch's
    /// subtitle ("On. Copy the link below.") already introduces it.
    @ViewBuilder
    private var urlReveal: some View {
        if overlayEnabled {
            VStack(alignment: .leading, spacing: DSSpace.s2) {
                HStack(spacing: DSSpace.s2) {
                    if streamerMode { StreamerModeBadge() }

                    Text(verbatim: StreamerMode.mask(overlayURL, style: .url, isOn: streamerMode))
                        .font(.system(size: DSFont.Size.md, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    CopyButton(
                        text: overlayURL,
                        isDisabled: streamerMode,
                        accessibilityLabel: "Copy overlay URL"
                    )
                }
                .padding(.horizontal, DSSpace.s4)
                // s2, not s3: with the switch on, this step is the tallest
                // state and must fit the 443pt step area without scrolling.
                .padding(.vertical, DSSpace.s2)
                .background(
                    RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )

                Text("In OBS: Sources → + → Browser, then paste this link.")
                    .font(.system(size: DSFont.Size.sm))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, DSSpace.s4)
            }
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: - Private Helpers

    /// Flip both servers as one. Notifications fire in the same order
    /// `AppDelegate` listens for them.
    ///
    /// Both preferences are written before either notification posts, so each
    /// server's handler already sees the final state of the other.
    private func setOverlayEnabled(_ enabled: Bool) {
        websocketEnabled = enabled
        widgetHTTPEnabled = enabled

        NotificationCenter.default.postWebSocketServerChanged()
        NotificationCenter.default.post(name: .widgetHTTPServerChanged, object: nil)
    }
}

// MARK: - Preview

#Preview("Off, light") {
    OnboardingOBSWidgetStepView(websocketEnabled: .constant(false))
        .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.stepAreaHeight)
        .preferredColorScheme(.light)
}

/// The overlay switch reads on only when the widget server is on too, which
/// this preview's `@AppStorage` may not be; turn it on in the canvas to check
/// the tallest state (about 272pt of extras).
#Preview("Dark") {
    OnboardingOBSWidgetStepView(websocketEnabled: .constant(true))
        .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.stepAreaHeight)
        .preferredColorScheme(.dark)
}
