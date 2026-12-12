//
//  OnboardingCompletionViewTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-26.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import XCTest
import SwiftUI
@testable import WolfWave

/// `OnboardingCompletionView`: the dismiss timing, the VoiceOver rule (no auto-dismiss while it is
/// running), and the Skipped vs Completed copy.
@MainActor
final class OnboardingCompletionViewTests: XCTestCase {

    // MARK: - Dismiss Contract

    /// The view auto-dismisses after the animation window: a 280ms hero beat
    /// plus its `dismissDelay` (the delay alone under Reduce Motion). The real
    /// 12 s `autoDismissDelay` is pinned separately below; this injects a short
    /// one so the contract runs fast, and tests it with a generous timeout.
    func testOnDismissFiresAfterAnimationWindow() async {
        let expectation = expectation(description: "onDismiss invoked")
        expectation.assertForOverFulfill = false

        let view = OnboardingCompletionView(
            onDismiss: { expectation.fulfill() },
            dismissDelay: .milliseconds(200)
        )

        // Render off-screen to trigger `.task`.
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        // Force a layout pass so the task modifier fires.
        host.layoutSubtreeIfNeeded()

        await fulfillment(of: [expectation], timeout: 10.0)
    }

    // MARK: - VoiceOver Policy

    func testAutoDismissIsOffWhileVoiceOverRuns() {
        XCTAssertFalse(OnboardingCompletionView.shouldAutoDismiss(voiceOverEnabled: true))
    }

    func testAutoDismissIsOnWithoutVoiceOver() {
        XCTAssertTrue(OnboardingCompletionView.shouldAutoDismiss(voiceOverEnabled: false))
    }

    // MARK: - Style Copy

    func testSkippedStyleUsesLighterCopy() {
        XCTAssertEqual(OnboardingCompletionView.Style.skipped.title, "No problem.")
        XCTAssertTrue(OnboardingCompletionView.Style.skipped.message.contains("Settings"))
    }

    /// Both endings point at the menu bar, because the old Menu Bar step is
    /// now part of this screen and Skip setup must not skip it.
    func testBothEndingsPointAtTheMenuBar() {
        for style in [OnboardingCompletionView.Style.completed, .skipped] {
            XCTAssertTrue(style.message.contains("menu bar"), "\(style) never says where WolfWave lives")
            XCTAssertTrue(style.accessibilitySummary.contains("menu bar"))
        }
    }

    /// Long enough to read the menu bar hint, short enough not to feel stuck.
    func testAutoDismissDelayLeavesTimeToRead() {
        XCTAssertGreaterThanOrEqual(OnboardingCompletionView.autoDismissDelay, .seconds(4))
    }

    /// The screen that teaches where the wolf lives stays up long enough for a
    /// slow reader to find it (WCAG 2.2.1 timing), and still closes on its own.
    func testAutoDismissDelayIsAboutTwelveSeconds() {
        XCTAssertGreaterThanOrEqual(OnboardingCompletionView.autoDismissDelay, .seconds(10))
        XCTAssertLessThanOrEqual(OnboardingCompletionView.autoDismissDelay, .seconds(15))
    }

    /// The pointer that clicked Finish starts inside the window, so its first
    /// nudge must not cancel the timer; only a return after leaving does.
    func testHoverCancelsAutoDismissOnlyAfterThePointerLeaves() {
        XCTAssertFalse(OnboardingCompletionView.hoverCancelsAutoDismiss(hovering: true, pointerHasLeft: false))
        XCTAssertFalse(OnboardingCompletionView.hoverCancelsAutoDismiss(hovering: false, pointerHasLeft: false))
        XCTAssertFalse(OnboardingCompletionView.hoverCancelsAutoDismiss(hovering: false, pointerHasLeft: true))
        XCTAssertTrue(OnboardingCompletionView.hoverCancelsAutoDismiss(hovering: true, pointerHasLeft: true))
    }

    /// A fresh view waits the full production delay unless a test overrides it.
    func testDefaultDismissDelayIsTheProductionDelay() {
        let view = OnboardingCompletionView(onDismiss: {})
        XCTAssertEqual(view.dismissDelay, OnboardingCompletionView.autoDismissDelay)
    }

    func testCompletedAndSkippedCopyDiffer() {
        let completed = OnboardingCompletionView.Style.completed
        let skipped = OnboardingCompletionView.Style.skipped
        XCTAssertNotEqual(completed.title, skipped.title)
        XCTAssertNotEqual(completed.message, skipped.message)
        XCTAssertNotEqual(completed.accessibilitySummary, skipped.accessibilitySummary)
    }

    // MARK: - Copyright

    /// The footer names the configured holder, not a hardcoded one, so a fork
    /// that sets `COPYRIGHT_HOLDER` sees its own name.
    func testCopyrightLineUsesConfiguredHolder() {
        XCTAssertEqual(
            OnboardingCompletionView.copyrightLine(year: 2030, holder: "Fork Co."),
            "© 2030 Fork Co."
        )
        XCTAssertEqual(
            OnboardingCompletionView.copyrightLine(year: 2030),
            "© 2030 \(AppConstants.AppInfo.copyrightHolder)"
        )
    }
}
