//
//  AsyncActionButtonTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-08-19.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import XCTest
import SwiftUI
import AppKit
@testable import WolfWave

/// `AsyncActionButton` renders (title, icon, destructive role, disabled), never runs its action at
/// construction, pins its width via `stableWidth`, and draws tinted `.bordered` labels with the
/// contrast-safe glyph colour.
@MainActor
final class AsyncActionButtonTests: XCTestCase {

    func testRendersWithTitle() {
        let view = AsyncActionButton(title: "Join Channel") {}
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
        XCTAssertGreaterThan(host.fittingSize.height, 0)
    }

    func testRendersWithIcon() {
        let view = AsyncActionButton(
            title: "Fetch link",
            systemImage: "arrow.down.circle",
            style: .borderedProminent
        ) {}
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
    }

    func testRendersDestructiveRole() {
        let view = AsyncActionButton(title: "Clear Queue", role: .destructive) {}
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
    }

    func testRendersDisabled() {
        let view = AsyncActionButton(title: "Apply", isDisabled: true) {}
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
    }

    func testActionNotInvokedAtConstruction() {
        // We can't synthesize a click in unit tests without a window, so this
        // pins the other half of the contract: constructing and laying out the
        // button must never run the action.
        let ran = Ran()
        let view = AsyncActionButton(title: "Export Logs") { ran.value = true }
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        XCTAssertFalse(ran.value)
        XCTAssertGreaterThan(host.fittingSize.height, 0)
    }

    func testStableWidthIsWiderThanBareSpinner() {
        // The width lock must measure the idle label, not just whatever state
        // is showing, or the button would shrink to spinner width mid-action.
        let button = AsyncActionButton(title: "A very long action title") {}
        let buttonHost = NSHostingView(rootView: button)
        buttonHost.layoutSubtreeIfNeeded()

        let spinnerHost = NSHostingView(
            rootView: ProgressView().progressViewStyle(.circular).controlSize(.mini)
        )
        spinnerHost.layoutSubtreeIfNeeded()

        XCTAssertGreaterThan(buttonHost.fittingSize.width, spinnerHost.fittingSize.width)
    }

    func testCancelledRunReturnsToIdleEvenWithoutThrowing() {
        // An action that ignores cancellation and returns normally must not
        // leave the button parked on the disabled spinner.
        XCTAssertEqual(
            AsyncActionButton.completionPhase(threw: false, cancelled: true, showsSuccess: true), .idle)
        XCTAssertEqual(
            AsyncActionButton.completionPhase(threw: true, cancelled: true, showsSuccess: true), .idle)
    }

    func testCompletionPhaseForFinishedRuns() {
        XCTAssertEqual(
            AsyncActionButton.completionPhase(threw: false, cancelled: false, showsSuccess: true), .succeeded)
        XCTAssertEqual(
            AsyncActionButton.completionPhase(threw: false, cancelled: false, showsSuccess: false), .idle)
        XCTAssertEqual(
            AsyncActionButton.completionPhase(threw: true, cancelled: false, showsSuccess: true), .idle)
    }

    // MARK: - Tinted label contrast

    func testBorderedTintedLabelsUseDarkerGlyphInLight() {
        // A tinted `.bordered` label sits on a wash of its own tint, so in Light
        // it must use the darker glyph token, not the raw semantic tint.
        XCTAssertEqual(
            AsyncActionButton.tintedLabelColor(for: DSColor.warning, style: .bordered, in: .light),
            DSColor.glyphWarningLight)
        XCTAssertEqual(
            AsyncActionButton.tintedLabelColor(for: DSColor.success, style: .bordered, in: .light),
            DSColor.glyphSuccessLight)
    }

    func testBorderedTintedLabelsKeepTintInDark() {
        XCTAssertEqual(
            AsyncActionButton.tintedLabelColor(for: DSColor.warning, style: .bordered, in: .dark),
            DSColor.warning)
        XCTAssertEqual(
            AsyncActionButton.tintedLabelColor(for: DSColor.success, style: .bordered, in: .dark),
            DSColor.success)
    }

    func testProminentAndBorderlessTintedLabelsKeepButtonStyleColour() {
        // `.borderedProminent` draws on a solid fill and `.borderless` has no
        // wash, so neither overrides the style's own label colour.
        XCTAssertNil(
            AsyncActionButton.tintedLabelColor(for: DSColor.warning, style: .borderedProminent, in: .light))
        XCTAssertNil(
            AsyncActionButton.tintedLabelColor(for: DSColor.success, style: .borderless, in: .light))
    }

    func testRendersTintedBordered() {
        let view = AsyncActionButton(title: "Hold", systemImage: "pause.fill", tint: DSColor.warning) {}
            .environment(\.colorScheme, .light)
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
    }

    // MARK: - Helpers

    /// Reference box so the escaping action closure can record a call without
    /// capturing a `var` in a way the compiler rejects.
    private final class Ran {
        var value = false
    }
}
