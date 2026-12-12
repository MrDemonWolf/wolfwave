//
//  OnboardingPreviewFrame.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// Marks an onboarding preview as an example: a small "Example" badge on its
/// top edge, no clicks, and one VoiceOver element with the caller's label.
///
/// Adds no height and no extra card: the badge sits on the preview's top edge
/// and each preview draws its own surface, so there is never a card inside a
/// card. The badge goes top-trailing because that is the one corner every
/// preview leaves clear (the Discord header, the chat names, and the banner
/// icon all sit top-leading).
///
/// The badge is hidden from VoiceOver because the label already starts with
/// "Example:" (see `OnboardingSample.Label`).
struct OnboardingPreviewFrame<Content: View>: View {

    // MARK: - Properties

    /// The one sentence VoiceOver reads for the whole preview. Start it with
    /// "Example:" and keep emoji out of it.
    let accessibilityLabel: String
    /// UI-test handle, `onboarding.preview.<step>`.
    let accessibilityIdentifier: String
    /// The preview itself. It draws its own surface.
    @ViewBuilder var content: () -> Content

    /// The badge text.
    static var badgeText: String { "Example" }

    // MARK: - Body

    var body: some View {
        content()
            .frame(maxWidth: .infinity)
            // Previews are pictures of a result, never controls. This keeps a
            // reused Settings view (hover help, pointer cursor) from reacting.
            .allowsHitTesting(false)
            .overlay(alignment: .topTrailing) {
                badge
                    .padding(.trailing, DSSpace.s4)
                    // Centers the badge on the preview's top edge, so it
                    // costs no layout height.
                    .alignmentGuide(.top) { $0[VerticalAlignment.center] }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier(accessibilityIdentifier)
    }

    // MARK: - Badge

    /// "Example" in a window-colored capsule with a hairline edge, so it reads
    /// on top of any preview surface in Light and Dark.
    private var badge: some View {
        Text(Self.badgeText)
            .font(.system(size: DSFont.Size.xs, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, DSSpace.s2)
            .padding(.vertical, DSSpace.s0)
            .background(Capsule().fill(Color(nsColor: .windowBackgroundColor)))
            .overlay(Capsule().stroke(Color.primary.opacity(0.14), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

// MARK: - Preview

/// A stand-in preview surface for the frame's own previews.
private struct PreviewFrameSampleSurface: View {
    var body: some View {
        Text("Preview content")
            .font(.system(size: DSFont.Size.base))
            .frame(maxWidth: .infinity, minHeight: 80)
            .subtleCardShell(cornerRadius: DSRadius.lg2)
    }
}

#Preview("Light") {
    OnboardingPreviewFrame(
        accessibilityLabel: "Example: a sample preview.",
        accessibilityIdentifier: "onboarding.preview.sample"
    ) {
        PreviewFrameSampleSurface()
    }
    .padding(DSSpace.s8)
    .frame(width: DSDimension.Onboarding.contentMaxWidth + DSSpace.s8 * 2)
    .preferredColorScheme(.light)
}

#Preview("Dark") {
    OnboardingPreviewFrame(
        accessibilityLabel: "Example: a sample preview.",
        accessibilityIdentifier: "onboarding.preview.sample"
    ) {
        PreviewFrameSampleSurface()
    }
    .padding(DSSpace.s8)
    .frame(width: DSDimension.Onboarding.contentMaxWidth + DSSpace.s8 * 2)
    .preferredColorScheme(.dark)
}

/// The tallest first-visit step (Alerts) at the real window size, with stand-ins
/// for the wizard's fixed chrome (60pt progress header, 1pt divider, 56pt
/// footer). Checks that the example and the controls fit the 443pt step area
/// without scrolling.
#Preview("Tallest step at window size") {
    VStack(spacing: 0) {
        Color.clear.frame(height: 60)
        Divider()
        OnboardingStepScaffold(
            title: "Get alerts on your Mac",
            description: "Pick which banners WolfWave shows.",
            icon: { BrandTileGlyph.symbol("bell.badge.fill", tint: .red) },
            extras: {
                VStack(alignment: .leading, spacing: DSSpace.s4) {
                    OnboardingPreviewFrame(
                        accessibilityLabel: OnboardingSample.Label.alerts,
                        accessibilityIdentifier: "onboarding.preview.alerts"
                    ) {
                        OnboardingAlertPreview(content: OnboardingSample.alertContent)
                    }
                    .frame(maxWidth: OnboardingAlertPreview.maxWidth)
                    .frame(maxWidth: .infinity)
                    // Stand-in for the Allow notifications pill.
                    Capsule()
                        .fill(.quaternary)
                        .frame(height: DSDimension.Onboarding.primaryButtonHeight + DSSpace.s1)
                    VStack(spacing: 0) {
                        ForEach(["Song change alerts", "Skip vote started", "Skip vote passed"], id: \.self) { title in
                            OnboardingToggleCard(
                                icon: "bell.badge",
                                iconColor: .orange,
                                title: title,
                                subtitle: "Each time the track changes.",
                                isOn: .constant(true),
                                accessibilityLabel: title,
                                accessibilityIdentifier: "preview.\(title)",
                                showsCardBackground: false,
                                density: .compact
                            )
                        }
                    }
                    .subtleCardShell(cornerRadius: DSRadius.lg2)
                }
            }
        )
        Color.clear.frame(height: 56)
    }
    .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.windowHeight)
}
