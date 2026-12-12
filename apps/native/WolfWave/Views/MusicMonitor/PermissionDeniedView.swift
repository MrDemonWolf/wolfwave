//
//  PermissionDeniedView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-07.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI
import AppKit

// MARK: - Inline banner (State 1)

/// Inline "Music access denied" banner shown at the top of the Music section
/// (`MusicMonitorSettingsView`, in the General pane) while the Automation grant
/// is denied. Hosts the primary "Open System Settings" CTA, a "Show me how"
/// link to `PermissionInstructionSheet`, and a "Try again" recheck.
struct PermissionDeniedBanner: View {

    /// Opens System Settings at the Automation pane.
    var onOpenSystemSettings: () -> Void
    /// Re-probes the grant and returns the new state; awaited by
    /// `MusicPermissionRecheckButton`, which reports the actual result.
    var onTryAgain: () async -> MusicPermissionState
    /// Presents `PermissionInstructionSheet`.
    var onShowInstructions: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: DSSpace.s7) {
            iconStack

            VStack(alignment: .leading, spacing: DSSpace.s2) {
                HStack(spacing: DSSpace.s2) {
                    Text("Let WolfWave read what's playing.")
                        .font(.system(size: DSFont.Size.lg, weight: .bold))
                        .lineLimit(2)

                    Image(systemName: "lock.fill")
                        .font(.system(size: DSFont.Size.body, weight: .semibold))
                        .foregroundStyle(DSColor.warning)
                        .accessibilityHidden(true)
                }

                Text("Turn on Music access so WolfWave can show your current track on Twitch, Discord, "
                    + "and your overlay. It also powers your play controls and song requests.")
                    .font(.system(size: DSFont.Size.body))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: DSSpace.s2) {
                    Button(action: onOpenSystemSettings) {
                        HStack(spacing: DSSpace.s1) {
                            Text("Open System Settings")
                            Image(systemName: "chevron.right")
                                .font(.system(size: DSFont.Size.xs, weight: .semibold))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)

                    Button("Show me how", action: onShowInstructions)
                        .buttonStyle(.bordered)
                        .controlSize(.regular)

                    MusicPermissionRecheckButton(onTryAgain: onTryAgain)

                    Spacer(minLength: 0)
                }
                .padding(.top, DSSpace.s1)

            }
        }
        .padding(DSSpace.s7)
        .cardStyleUnpadded()
        // `.contain`, not `.combine`: combining would merge the three recovery
        // buttons into one label and hide them as separate VoiceOver targets.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Music access required. Open System Settings to grant Automation access for the Music app.")
    }

    /// Flat tinted circle + SF Symbol, matching the macOS System Settings
    /// Privacy pane idiom. No gradient, drop shadow, or floating badge. The
    /// locked state is carried by the title-row glyph and the copy instead.
    @ViewBuilder
    private var iconStack: some View {
        ZStack {
            Circle()
                .fill(DSColor.warning.opacity(0.12))
            Image(systemName: "music.note")
                .font(.system(size: DSFont.Size.x2xl, weight: .semibold))
                .foregroundStyle(DSColor.warning)
        }
        .frame(width: 52, height: 52)
        .accessibilityHidden(true)
    }
}

// MARK: - Instruction sheet (State 2)

/// Modal sheet walking the user through Privacy & Security → Automation.
/// Reached from "Show me how" on the banner.
struct PermissionInstructionSheet: View {

    /// Closes the sheet ("Not now"). Works here because this is a real SwiftUI
    /// `.sheet`, not an AppKit-hosted window.
    @Environment(\.dismiss) private var dismiss
    /// Opens System Settings at the Automation pane.
    var onOpenSystemSettings: () -> Void
    /// Re-probes the grant and returns the new state.
    var onTryAgain: () async -> MusicPermissionState

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s7) {
            HStack(spacing: DSSpace.s4) {
                ZStack {
                    RoundedRectangle(cornerRadius: DSRadius.lg2, style: .continuous)
                        .fill(LinearGradient(
                            colors: [
                                AppConstants.Brand.appleMusicSurfaceEnd,
                                AppConstants.Brand.appleMusicSurfaceStart
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    Image(systemName: "music.note")
                        .font(.system(size: DSFont.Size.x2xl, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: DSSpace.s0) {
                    Text("Grant access to Music")
                        .font(.system(size: DSFont.Size.lg, weight: .bold))
                    Text("Three steps · takes about ten seconds")
                        .font(.system(size: DSFont.Size.body))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: DSSpace.s4) {
                step(n: 1) {
                    Text("Click \(Text("Open System Settings").bold()) below.")
                }
                step(n: 2) {
                    Text("In \(Text("Privacy & Security → Automation").bold()), find \(Text("WolfWave").bold()) and turn on \(Text("Music").bold()).")
                }
                step(n: 3) {
                    Text("Come back here. WolfWave will pick up the next track automatically.")
                }
            }

            AutomationRowPreview()

            Spacer()

            HStack(spacing: DSSpace.s2) {
                Button("Not now") { dismiss() }
                    .buttonStyle(.borderless)
                Spacer()
                MusicPermissionRecheckButton(onTryAgain: onTryAgain)

                Button {
                    onOpenSystemSettings()
                } label: {
                    Text("Open System Settings")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, DSSpace.s2)
        }
        .padding(DSSpace.s9)
        .frame(width: 480, height: 520)
    }

    /// Builds a single numbered "step" row: a circled index plus instruction text.
    ///
    /// - Parameters:
    ///   - n: 1-based step number shown inside the circle.
    ///   - content: ViewBuilder closure returning the instruction `Text`.
    /// - Returns: A horizontally-aligned step row.
    private func step(n: Int, @ViewBuilder content: () -> Text) -> some View {
        HStack(alignment: .top, spacing: DSSpace.s4) {
            ZStack {
                Circle()
                    .fill(Color.accentColor)
                Text("\(n)")
                    .font(.system(size: DSFont.Size.sm, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 22, height: 22)

            content()
                .font(.system(size: DSFont.Size.base))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Automation row preview

/// Mini visual of the System Settings → Automation row the user is told to flip.
/// Helps them recognize it once they get there.
struct AutomationRowPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s2) {
            Text("System Settings → Privacy & Security → Automation")
                .sectionEyebrow()

            HStack(spacing: DSSpace.s3) {
                wolfMark
                Text("WolfWave").font(.system(size: DSFont.Size.base, weight: .semibold))
                Image(systemName: "chevron.right")
                    .font(.system(size: DSFont.Size.xs, weight: .semibold))
                    .foregroundStyle(.tertiary)
                appleMusicMark
                Text("Music").font(.system(size: DSFont.Size.base))
                Spacer()
                Capsule()
                    .fill(.quaternary)
                    .frame(width: 36, height: 20)
                    .overlay(alignment: .leading) {
                        Circle()
                            .fill(.white)
                            .frame(width: 16, height: 16)
                            .padding(DSSpace.s0)
                            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    }
            }
        }
        .padding(DSSpace.s4)
        .cardStyleUnpadded()
    }

    /// WolfWave's app icon at row size, or a blue gradient tile when the
    /// `AppIcon` image can't be resolved by name.
    @ViewBuilder
    private var wolfMark: some View {
        if let _ = NSImage(named: "AppIcon") {
            Image("AppIcon")
                .resizable()
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: DSRadius.xs))
        } else {
            RoundedRectangle(cornerRadius: DSRadius.xs)
                .fill(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 20, height: 20)
        }
    }

    /// Approximation of the Music app icon (brand gradient tile + note glyph).
    /// Drawn, not the real icon, so no Apple artwork ships in the bundle.
    @ViewBuilder
    private var appleMusicMark: some View {
        RoundedRectangle(cornerRadius: DSRadius.xs)
            .fill(LinearGradient(
                colors: [AppConstants.Brand.appleMusicPulseStart, AppConstants.Brand.appleMusicPulseEnd],
                startPoint: .top, endPoint: .bottom
            ))
            .frame(width: 20, height: 20)
            .overlay(
                Image(systemName: "music.note")
                    .font(.system(size: DSFont.Size.xs, weight: .bold))
                    .foregroundStyle(.white)
            )
    }
}

// MARK: - Empty Now Playing card (State 3)

/// Empty/disabled Now Playing card shown in place of the hero card while the
/// Music grant is denied.
struct PermissionPausedNowPlayingCard: View {
    var body: some View {
        HStack(spacing: DSSpace.s5) {
            ZStack {
                RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                    .fill(.quaternary.opacity(0.5))
                Image(systemName: "pause.circle.fill")
                    .font(.system(size: DSFont.Size.x2xl, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 56, height: 56)

            VStack(alignment: .leading, spacing: DSSpace.s0) {
                Text("Paused until Music access is on")
                    .font(.system(size: DSFont.Size.md, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Your current track lands here the moment you turn it on above.")
                    .font(.system(size: DSFont.Size.body))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            StatusChip(text: "Paused", color: DSColor.warning, systemImage: StatusChip.StateGlyph.paused)
        }
        .padding(DSSpace.s6)
        .cardStyleUnpadded()
    }
}

#Preview("Banner") {
    PermissionDeniedBanner(
        onOpenSystemSettings: {},
        onTryAgain: { .denied },
        onShowInstructions: {}
    )
    .padding()
    .frame(width: 720)
    .background(Color(nsColor: .underPageBackgroundColor))
}

#Preview("Instruction sheet") {
    PermissionInstructionSheet(
        onOpenSystemSettings: {},
        onTryAgain: { .denied }
    )
}

#Preview("Paused now playing") {
    PermissionPausedNowPlayingCard()
        .padding()
        .frame(width: 720)
}
