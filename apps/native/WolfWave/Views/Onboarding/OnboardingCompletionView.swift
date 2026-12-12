//
//  OnboardingCompletionView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-03-20.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// The screen every onboarding ending reaches (Finish and Skip setup): a short
/// headline, then where WolfWave lives, shown as a drawn menu bar with an arrow
/// at the wolf. That pointer used to be its own last step, which Skip setup
/// jumped past; here nobody misses it.
///
/// Dismisses itself after `autoDismissDelay` (12 s) unless VoiceOver is running
/// (a screen reader user needs time to hear it), the user clicks the window, or
/// the pointer comes back into it after leaving, any of which cancels the
/// timer. The pointer that just clicked Finish starts inside, so moving it there
/// doesn't count. Only the **Done** button, bound to Return, closes it early; a
/// click elsewhere does not.
struct OnboardingCompletionView: View {

    // MARK: - Types

    /// Which ending the wizard reached.
    enum Style: Equatable {
        /// The user walked (or finished) the wizard.
        case completed
        /// The user chose Skip setup. Lighter copy, same exit.
        case skipped

        /// Large headline.
        var title: String {
            switch self {
            case .completed: return "Howl yeah, you're set."
            case .skipped: return "No problem."
            }
        }

        /// Secondary line under the headline.
        var message: String {
            switch self {
            case .completed:
                return "WolfWave lives in your menu bar. Click the wolf to see what's playing or open Settings."
            case .skipped:
                return "Set things up any time in Settings. Click the wolf in your menu bar to open it."
            }
        }

        /// What VoiceOver reads for the headline + message group, replacing both.
        var accessibilitySummary: String {
            switch self {
            case .completed: return "Setup complete. WolfWave is in your menu bar."
            case .skipped: return "Setup skipped. WolfWave is in your menu bar. Finish setup any time in Settings."
            }
        }
    }

    // MARK: - Properties

    /// Called after the animation sequence to dismiss the onboarding window.
    var onDismiss: () -> Void

    /// Which ending to show. Defaults to the full celebration.
    var style: Style = .completed

    // MARK: - Animation State

    /// Drives the hero mark's drop-in. Set first by the entrance `.task`.
    @State private var showHero = false
    /// Drives the fade-in of the text, pointer, Done button, and copyright line.
    /// Set after a short beat so the text lands once the mark has settled.
    @State private var showText = false

    /// Guards `onDismiss` so the auto-timer and Done can't both fire it.
    @State private var didDismiss = false

    /// Set when the pointer comes back into the window or the user clicks it.
    /// The auto-dismiss timer checks it and stands down for good, so a user
    /// reading the menu bar pointer never has the screen vanish under them.
    @State private var autoDismissCancelled = false

    /// Set once the pointer has left the window. The click on Finish or Skip
    /// setup leaves the pointer inside, so only an entry after a leave counts
    /// as someone coming back to read.
    @State private var pointerHasLeft = false

    /// When on, both flags flip at once with no animation, and the auto-dismiss
    /// wait is the delay alone.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: - Layout Constants

    /// Hero mark edge, shared with the Welcome step so the two bookends match.
    private static let heroSize: CGFloat = OnboardingWelcomeStepView.heroSize

    /// How long the screen stays up on its own: long enough to read the
    /// headline, find the wolf in the menu bar, and read the pointer, even at a
    /// slow pace. Coming back to the window or clicking it cancels the timer.
    static let autoDismissDelay: Duration = .seconds(12)

    /// The wait this instance uses. Production keeps `autoDismissDelay`; tests
    /// pass a short one so the dismiss contract runs without a 12 s wait.
    var dismissDelay: Duration = OnboardingCompletionView.autoDismissDelay

    // MARK: - Body

    var body: some View {
        VStack(spacing: DSSpace.s7) {
            Spacer(minLength: DSSpace.s6)

            WolfHeroMark(
                size: Self.heroSize,
                style: .brandGradient
            )
            .offset(y: showHero ? 0 : -DSSpace.s10)
            .opacity(showHero ? 1 : 0)
            .animation(
                reduceMotion
                    ? .none
                    : .interpolatingSpring(stiffness: 200, damping: 14),
                value: showHero
            )

            VStack(spacing: DSSpace.s2) {
                Text(style.title)
                    .font(.system(size: DSFont.Size.x3xl, weight: .bold))
                    .multilineTextAlignment(.center)

                Text(style.message)
                    .font(.system(size: DSFont.Size.base))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: DSDimension.Onboarding.contentMaxWidth)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(style.accessibilitySummary)
            .accessibilityAddTraits(.isHeader)
                .modifier(FadeIn(isVisible: showText, reduceMotion: reduceMotion))

            MenuBarPointer()
                .padding(.horizontal, DSSpace.s10)
                .modifier(FadeIn(isVisible: showText, reduceMotion: reduceMotion))

            Button("Done") { dismissOnce() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .pointerCursor()
                .accessibilityHint("Closes setup")
                .accessibilityIdentifier("onboarding.done")
                .modifier(FadeIn(isVisible: showText, reduceMotion: reduceMotion))

            Spacer(minLength: DSSpace.s6)

            Text(Self.copyrightLine)
                .font(.system(size: DSFont.Size.xs))
                .foregroundStyle(.secondary)
                .padding(.bottom, DSSpace.s4)
                .modifier(FadeIn(isVisible: showText, reduceMotion: reduceMotion))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        // A click, or the pointer coming back after leaving, means someone is
        // reading: stop the timer and let Done close the screen. A stray click
        // no longer dismisses it.
        .contentShape(Rectangle())
        .onHover { hovering in
            if Self.hoverCancelsAutoDismiss(hovering: hovering, pointerHasLeft: pointerHasLeft) {
                autoDismissCancelled = true
            }
            if !hovering { pointerHasLeft = true }
        }
        .simultaneousGesture(TapGesture().onEnded { autoDismissCancelled = true })
        // Entrance sequence. The `.task` is cancelled if the view goes away,
        // and each sleep is followed by a cancellation check so a closed window
        // never fires `onDismiss` late.
        .task {
            let autoDismiss = Self.shouldAutoDismiss(
                voiceOverEnabled: NSWorkspace.shared.isVoiceOverEnabled
            ) && !UITestMode.holdsCompletion
            showHero = true
            if reduceMotion {
                showText = true
            } else {
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled else { return }
                showText = true
            }
            guard autoDismiss else { return }
            try? await Task.sleep(for: dismissDelay)
            guard !Task.isCancelled, !autoDismissCancelled else { return }
            dismissOnce()
        }
    }

    // MARK: - Auto-Dismiss Policy

    /// Whether the screen should close itself after the animation.
    ///
    /// VoiceOver users need the time to hear the message and can press Done
    /// when ready, so the timer is off while VoiceOver runs.
    static func shouldAutoDismiss(voiceOverEnabled: Bool) -> Bool {
        !voiceOverEnabled
    }

    /// Whether a hover event cancels the auto-dismiss timer.
    ///
    /// The screen appears right where the user clicked Finish or Skip setup,
    /// so the pointer starts inside and its first nudge reports `hovering`.
    /// Counting that would cancel the timer for almost every mouse user. Only
    /// an entry after the pointer has left counts.
    ///
    /// - Parameters:
    ///   - hovering: The pointer is inside the window.
    ///   - pointerHasLeft: The pointer has left the window since it appeared.
    static func hoverCancelsAutoDismiss(hovering: Bool, pointerHasLeft: Bool) -> Bool {
        hovering && pointerHasLeft
    }

    // MARK: - Dismiss

    /// Fires `onDismiss` at most once, whether triggered by the auto-timer or
    /// the Done button.
    private func dismissOnce() {
        guard !didDismiss else { return }
        didDismiss = true
        onDismiss()
    }

    // MARK: - Copyright

    /// Footer line with the current year and the configured holder.
    private static var copyrightLine: String {
        copyrightLine(year: Calendar.current.component(.year, from: Date()))
    }

    /// Builds the footer line. The holder defaults to
    /// `AppConstants.AppInfo.copyrightHolder` (overridable through
    /// `COPYRIGHT_HOLDER`), so a fork's name shows here as it does in About.
    static func copyrightLine(
        year: Int,
        holder: String = AppConstants.AppInfo.copyrightHolder
    ) -> String {
        "© \(year) \(holder)"
    }
}

// MARK: - Fade In

/// The text, pointer, and button fade in together once the hero has landed.
private struct FadeIn: ViewModifier {
    let isVisible: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .animation(
                reduceMotion ? .none : .easeOut(duration: DSMotion.Duration.long),
                value: isVisible
            )
    }
}

// MARK: - Previews

#Preview("Completed") {
    OnboardingCompletionView(onDismiss: {})
        .frame(
            width: AppConstants.OnboardingUI.windowWidth,
            height: AppConstants.OnboardingUI.windowHeight
        )
}

#Preview("Skipped") {
    OnboardingCompletionView(onDismiss: {}, style: .skipped)
        .frame(
            width: AppConstants.OnboardingUI.windowWidth,
            height: AppConstants.OnboardingUI.windowHeight
        )
}
