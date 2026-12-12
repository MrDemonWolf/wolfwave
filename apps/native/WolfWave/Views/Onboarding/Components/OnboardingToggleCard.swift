//
//  OnboardingToggleCard.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-06-05.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// Onboarding toggle row: a tinted SF Symbol tile, a title + subtitle, and a
/// trailing switch inside a bordered card.
///
/// Shared by the Preferences and Notifications onboarding steps, which had
/// byte-identical private copies of this layout. Lives in `Onboarding/Components`
/// because it carries the onboarding design language (its own tile radius), not
/// the settings-pane look.
struct OnboardingToggleCard: View {

    // MARK: - Properties

    /// SF Symbol name for the leading tile.
    let icon: String
    /// Tint for the symbol and (washed out) the tile behind it.
    let iconColor: Color
    let title: String
    let subtitle: String
    /// The setting the switch edits.
    @Binding var isOn: Bool
    /// VoiceOver label for the switch. The switch's own label is hidden, so this
    /// is the only name it has.
    let accessibilityLabel: String
    /// UI-test identifier for the switch.
    let accessibilityIdentifier: String

    /// When `true` (default) the row draws its own bordered card. Set `false`
    /// to render a chrome-free row meant to live inside a shared grouped
    /// container (the Notifications step stacks three of these under one border).
    var showsCardBackground: Bool = true

    /// Row height. `.regular` (default) is the 60pt card; `.compact` trims the
    /// vertical padding to `DSSpace.s1h` for 44pt rows, so the Notifications
    /// step's three alerts fit under its banner example.
    var density: Density = .regular

    /// How tall the row is.
    enum Density {
        /// `contentPadding` on every side: 60pt rows.
        case regular
        /// `contentPadding` left and right, `DSSpace.s1h` top and bottom: 44pt rows.
        case compact
    }

    /// `false` inside a `.disabled` container (the Notifications step before
    /// the user allows alerts). Dims only the icon tile; the switch draws its
    /// own disabled look, and extra opacity on top made it vanish in Dark.
    @Environment(\.isEnabled) private var isEnabled

    // MARK: - Layout Constants

    /// Inner padding of every onboarding toggle card: this row and
    /// `OnboardingTintedToggleShell` share it, so the Discord, Overlay,
    /// Notifications, and Preferences cards line up the same way. Content that
    /// sits under a shell (Discord's status line) aligns to it too.
    nonisolated static let contentPadding: CGFloat = DSSpace.s5

    /// Opacity of the icon tile while disabled. The title and subtitle are
    /// never dimmed, so the row stays readable.
    private static let disabledTileOpacity: Double = 0.5

    // MARK: - Body

    var body: some View {
        if showsCardBackground {
            row.subtleCardShell(cornerRadius: DSRadius.lg2)
        } else {
            row
        }
    }

    /// Top and bottom padding for the current `density`.
    private var verticalPadding: CGFloat {
        switch density {
        case .regular: Self.contentPadding
        case .compact: DSSpace.s1h
        }
    }

    /// The row content: tinted icon tile, title + subtitle, trailing switch.
    /// `body` wraps it in the shared card shell unless the caller stacks the
    /// row inside its own grouped container.
    private var row: some View {
        HStack(spacing: DSSpace.s4) {
            ZStack {
                RoundedRectangle(cornerRadius: AppConstants.OnboardingUI.iconTileRadius, style: .continuous)
                    .fill(iconColor.opacity(0.15))
                    .frame(
                        width: AppConstants.OnboardingUI.iconTileSize,
                        height: AppConstants.OnboardingUI.iconTileSize
                    )

                Image(systemName: icon)
                    .font(.system(size: DSFont.Size.base, weight: .semibold))
                    .foregroundStyle(iconColor)
            }
            .opacity(isEnabled ? 1 : Self.disabledTileOpacity)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DSSpace.s0) {
                Text(title)
                    .font(.system(size: DSFont.Size.base, weight: .semibold))

                Text(subtitle)
                    .font(.system(size: DSFont.Size.sm))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Toggle("", isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .pointerCursor()
                .accessibilityLabel(accessibilityLabel)
                .accessibilityIdentifier(accessibilityIdentifier)
        }
        .padding(.horizontal, Self.contentPadding)
        .padding(.vertical, verticalPadding)
        .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: isEnabled)
    }
}

// MARK: - Tinted Toggle Card Shell

/// Card chrome for the onboarding "smart toggle" cards (Discord presence, OBS
/// Stream Widgets): a neutral opaque card when off that brightens with a
/// brand-tinted fill, stroke, and glow when on.
///
/// The off state is an opaque card with a 1pt `primary.opacity(0.14)` edge:
/// the subtler 0.06 hairline all but vanished against the dark window
/// background, so an off switch looked like it floated on nothing.
/// The Discord and OBS steps carried byte-identical copies of this chrome that
/// differed only in tint and glow numbers, so those stay parameters.
struct OnboardingTintedToggleShell: ViewModifier {
    /// Whether the feature is on; drives the tinted fill, stroke, and glow.
    let isOn: Bool
    /// Brand tint used for the enabled fill, stroke, and glow shadow.
    let tint: Color
    /// Opacity applied to `tint` for the enabled fill.
    let fillOpacity: Double
    /// Opacity applied to `tint` for the enabled glow shadow.
    let glowOpacity: Double
    /// Glow shadow blur radius.
    let glowRadius: CGFloat
    /// Glow shadow vertical offset.
    let glowYOffset: CGFloat

    /// Pads the content by `OnboardingToggleCard.contentPadding` (the same inset
    /// as the plain toggle card), then layers fill, hairline stroke, and glow. The on/off
    /// change fades through `.motionSafe`, so it snaps under Reduce Motion.
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: DSRadius.lg2, style: .continuous)
        return content
            .padding(OnboardingToggleCard.contentPadding)
            .background(
                shape.fill(isOn
                    ? tint.opacity(fillOpacity)
                    : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                shape.stroke(
                    isOn
                        ? tint.opacity(0.40)
                        : Color.primary.opacity(0.14),
                    lineWidth: isOn ? 0.5 : 1
                )
            )
            .shadow(
                color: isOn ? tint.opacity(glowOpacity) : .clear,
                radius: glowRadius, x: 0, y: glowYOffset
            )
            .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: isOn)
    }
}

extension View {
    /// Wraps an onboarding smart-toggle row in the tinted card shell:
    /// neutral card when off, brand-tinted fill + 0.40 stroke + glow when on.
    /// Includes the row's `OnboardingToggleCard.contentPadding` and the on/off
    /// animation.
    ///
    /// The tint numbers are per-brand on purpose, so each caller passes its own;
    /// see `OnboardingTintedToggleShell` for what each parameter controls.
    func onboardingTintedToggleShell(
        isOn: Bool,
        tint: Color,
        fillOpacity: Double,
        glowOpacity: Double,
        glowRadius: CGFloat,
        glowYOffset: CGFloat
    ) -> some View {
        modifier(OnboardingTintedToggleShell(
            isOn: isOn,
            tint: tint,
            fillOpacity: fillOpacity,
            glowOpacity: glowOpacity,
            glowRadius: glowRadius,
            glowYOffset: glowYOffset
        ))
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: DSSpace.s3) {
        OnboardingToggleCard(
            icon: "bell.badge",
            iconColor: .orange,
            title: "Song change alerts",
            subtitle: "A banner when the track changes.",
            isOn: .constant(true),
            accessibilityLabel: "Song change alerts",
            accessibilityIdentifier: "onboarding.toggle.songChange"
        )
        OnboardingToggleCard(
            icon: "power",
            iconColor: .blue,
            title: "Launch at login",
            subtitle: "Start WolfWave when you sign in.",
            isOn: .constant(false),
            accessibilityLabel: "Launch at login",
            accessibilityIdentifier: "onboarding.toggle.launch"
        )
    }
    .padding()
    .frame(width: 420)
}

#Preview("Compact, grouped") {
    VStack(spacing: 0) {
        OnboardingToggleCard(
            icon: "bell.badge",
            iconColor: .orange,
            title: "Song change alerts",
            subtitle: "Each time the track changes.",
            isOn: .constant(true),
            accessibilityLabel: "Song change alerts",
            accessibilityIdentifier: "onboarding.toggle.songChange",
            showsCardBackground: false,
            density: .compact
        )
        Divider()
        OnboardingToggleCard(
            icon: "hand.raised",
            iconColor: .purple,
            title: "Skip vote started",
            subtitle: "When chat starts a vote to skip.",
            isOn: .constant(false),
            accessibilityLabel: "Skip vote started",
            accessibilityIdentifier: "onboarding.toggle.voteStarted",
            showsCardBackground: false,
            density: .compact
        )
    }
    .subtleCardShell(cornerRadius: DSRadius.lg2)
    .padding()
    .frame(width: 440)
}
