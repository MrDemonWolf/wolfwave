//
//  OnboardingWelcomeStepView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-02-06.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// Hero welcome step: brand-tinted wolf mark, headline, plain-language
/// tagline, then the whole product at a glance: an example diagram of one
/// Apple Music song reaching Twitch chat, Discord, and the stream overlay.
/// Under it, the six setup steps that follow and a short privacy line.
struct OnboardingWelcomeStepView: View {

    // MARK: - Animation State

    // One flag per element so the entrance `.task` can reveal them in sequence.
    @State private var heroVisible = false
    @State private var titleVisible = false
    @State private var taglineVisible = false
    @State private var diagramVisible = false
    @State private var detailsVisible = false

    /// When on, every flag flips at once with no animation.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Vertical offset applied to text rows before they slide into place.
    private static let entranceRise: CGFloat = DSSpace.s5

    /// Seconds before the diagram's connectors start drawing. Lets the
    /// diagram finish fading in first, so the lines draw last.
    private static let connectorDelay: TimeInterval = 0.55

    // MARK: - Layout Constants

    /// Wolf hero mark size for both onboarding bookends: this screen and
    /// `OnboardingCompletionView`, which reads it from here so the first and
    /// last screens show the same wolf. Built from tokens so `bun run ds:lint`
    /// stays clean. Matches widget `tray` hero size.
    nonisolated static let heroSize: CGFloat = DSDimension.Onboarding.brandTileSize + DSSpace.s10 + DSSpace.s2

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: DSSpace.s4)

            WolfHeroMark(
                size: Self.heroSize,
                style: .brandGradient
            )
            .opacity(heroVisible ? 1 : 0)
            .scaleEffect(heroVisible ? 1 : 0.92)

            Text("Welcome to WolfWave")
                .font(.system(size: DSFont.Size.x3xl, weight: .bold))
                // The step's title, like each later step's scaffold title, so
                // VoiceOver heading navigation lands on step one too.
                .accessibilityAddTraits(.isHeader)
                .padding(.top, DSSpace.s6)
                .opacity(titleVisible ? 1 : 0)
                .offset(y: titleVisible ? 0 : Self.entranceRise)

            Text("Show what you play in Apple Music on Twitch, Discord, and your stream.")
                .font(.system(size: DSFont.Size.base))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, DSSpace.s1h)
                .opacity(taglineVisible ? 1 : 0)
                .offset(y: taglineVisible ? 0 : Self.entranceRise)

            OnboardingPreviewFrame(
                accessibilityLabel: OnboardingSample.Label.welcome,
                accessibilityIdentifier: "onboarding.preview.welcome"
            ) {
                OnboardingFlowDiagram(
                    title: OnboardingSample.title,
                    artist: OnboardingSample.artist,
                    connectorDelay: Self.connectorDelay
                )
            }
            .frame(maxWidth: DSDimension.Onboarding.contentMaxWidth)
            .padding(.top, DSSpace.s7)
            .opacity(diagramVisible ? 1 : 0)
            .offset(y: diagramVisible ? 0 : Self.entranceRise)

            details
                .padding(.top, DSSpace.s6)
                .opacity(detailsVisible ? 1 : 0)
                .offset(y: detailsVisible ? 0 : Self.entranceRise)

            Spacer(minLength: DSSpace.s4)
        }
        .padding(.horizontal, DSSpace.s10)
        .task { await revealInSequence() }
    }

    // MARK: - Details

    /// The steps that follow, how long setup takes, what WolfWave shares, and
    /// where the privacy policy lives, so first-launch consent is explicit.
    private var details: some View {
        VStack(spacing: DSSpace.s2) {
            Text("Next: \(OnboardingViewModel.OnboardingStep.setupPathSummary)")
                .font(.system(size: DSFont.Size.sm, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                // "›" reads as a symbol name, so VoiceOver gets a plain list.
                .accessibilityLabel(Self.setupPathSpoken)

            HStack(spacing: DSSpace.s1) {
                Text("About two minutes. WolfWave shares only what you turn on.")
                    .foregroundStyle(.secondary)

                if let url = URL(string: AppConstants.URLs.privacyPolicy) {
                    Link("Privacy policy", destination: url)
                        .pointerCursor()
                        .accessibilityLabel("Open WolfWave privacy policy")
                        .accessibilityIdentifier("onboarding.welcome.privacyLink")
                }
            }
            .font(.system(size: DSFont.Size.sm))
        }
    }

    /// The "Next:" line as VoiceOver reads it: the same steps, comma separated.
    private static var setupPathSpoken: String {
        let steps = OnboardingViewModel.OnboardingStep.allCases.dropFirst().map(\.accessibilityTitle)
        return "Next: " + steps.joined(separator: ", ")
    }

    // MARK: - Entrance

    /// Staggered entrance: hero springs in, then title, tagline, diagram, and
    /// the details rise and fade in sequence so the screen reads as a guided
    /// reveal rather than a single pop. The diagram's connectors draw last
    /// (`connectorDelay`). Under Reduce Motion everything appears at once.
    ///
    /// No cancellation checks between sleeps: if the step is left early the
    /// remaining flags just flip on a view that is going away.
    private func revealInSequence() async {
        if reduceMotion {
            heroVisible = true
            titleVisible = true
            taglineVisible = true
            diagramVisible = true
            detailsVisible = true
            return
        }
        let fade = Animation.easeOut(duration: DSMotion.Duration.slow)
        withMotionSafeAnimation(DSMotion.Spring.bouncy, reduceMotion: reduceMotion) {
            heroVisible = true
        }
        try? await Task.sleep(for: .milliseconds(140))
        withMotionSafeAnimation(DSMotion.Spring.gentle, reduceMotion: reduceMotion) {
            titleVisible = true
        }
        try? await Task.sleep(for: .milliseconds(110))
        withMotionSafeAnimation(fade, reduceMotion: reduceMotion) {
            taglineVisible = true
        }
        try? await Task.sleep(for: .milliseconds(110))
        withMotionSafeAnimation(fade, reduceMotion: reduceMotion) {
            diagramVisible = true
        }
        try? await Task.sleep(for: .milliseconds(110))
        withMotionSafeAnimation(fade, reduceMotion: reduceMotion) {
            detailsVisible = true
        }
    }
}

// MARK: - Preview

#Preview("Light") {
    OnboardingWelcomeStepView()
        .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.stepAreaHeight)
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    OnboardingWelcomeStepView()
        .frame(width: AppConstants.OnboardingUI.windowWidth, height: AppConstants.OnboardingUI.stepAreaHeight)
        .preferredColorScheme(.dark)
}
