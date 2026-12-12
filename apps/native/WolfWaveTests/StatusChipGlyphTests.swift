//
//  StatusChipGlyphTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-10-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit
import SwiftUI
import Testing
@testable import WolfWave

/// Pins the light-appearance glyph mapping behind `StatusChip` and
/// `CalloutBanner`.
///
/// The bright semantic tints read at about 2:1 on a 10% wash of themselves in
/// light appearance, so the glyph swaps to a darker `glyph…Light` token there.
/// These cases make sure every semantic state gets its darker glyph, dark mode
/// keeps the tint, and non-status colors (category tags) are never rewritten.
/// The footprint cases pin that a chip with `sizingLabels` keeps one width
/// across states while hugging a short label. Nothing here touches
/// process-global state.
@Suite("StatusChip glyph contrast")
struct StatusChipGlyphTests {

    // MARK: - Light appearance

    @Test(
        "Each semantic tint maps to its darker glyph in light mode",
        arguments: [
            (DSColor.success, DSColor.glyphSuccessLight),
            (DSColor.warning, DSColor.glyphWarningLight),
            (DSColor.error, DSColor.glyphErrorLight),
            (DSColor.info, DSColor.glyphInfoLight),
            (DSColor.neutral, DSColor.glyphNeutralLight)
        ]
    )
    func lightSemanticGlyphs(tint: Color, expected: Color) {
        #expect(DSColor.glyph(for: tint, in: .light) == expected)
        #expect(DSColor.glyph(for: tint, in: .light) != tint)
    }

    @Test("A non-status category tint passes through in light mode")
    func lightCategoryTintPassesThrough() {
        #expect(DSColor.glyph(for: .purple, in: .light) == .purple)
        #expect(DSColor.glyph(for: DSColor.partnerTwitch, in: .light) == DSColor.partnerTwitch)
    }

    // MARK: - Dark appearance

    @Test(
        "Dark mode keeps every semantic tint",
        arguments: [DSColor.success, DSColor.warning, DSColor.error, DSColor.info, DSColor.neutral]
    )
    func darkKeepsTint(tint: Color) {
        #expect(DSColor.glyph(for: tint, in: .dark) == tint)
    }

    // MARK: - Rendering

    @Test("Chip renders in both appearances")
    @MainActor
    func rendersInBothAppearances() {
        for scheme in [ColorScheme.light, .dark] {
            let view = StatusChip(text: "Live", color: DSColor.success, systemImage: StatusChip.StateGlyph.on)
                .environment(\.colorScheme, scheme)
            let host = NSHostingView(rootView: view)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width >= DSDimension.StatusChip.minWidth)
        }
    }

    // MARK: - Stable footprint

    /// Fitting width of a chip showing `text`, with the given sizing labels.
    @MainActor
    private func chipWidth(_ text: String, sizingLabels: [String] = []) -> CGFloat {
        let view = StatusChip(
            text: text,
            color: DSColor.neutral,
            systemImage: StatusChip.StateGlyph.off,
            sizingLabels: sizingLabels
        )
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.width
    }

    @Test("A short state keeps the footprint of the widest sizing label")
    @MainActor
    func shortStateKeepsFootprint() {
        let labels = ["Off", "Listening", "Discord not running"]
        let widest = chipWidth("Discord not running", sizingLabels: labels)
        for label in labels {
            #expect(chipWidth(label, sizingLabels: labels) == widest)
        }
        // The footprint is the widest label's own pill, not something wider.
        #expect(widest == chipWidth("Discord not running"))
    }

    @Test("Without sizing labels the chip hugs its own label")
    @MainActor
    func hugsWithoutSizingLabels() {
        #expect(chipWidth("Off") < chipWidth("Discord not running"))
        #expect(chipWidth("Off") >= DSDimension.StatusChip.minWidth)
    }
}

/// Pins how a `ToggleSettingRow` speaks its switch and its status chip.
///
/// Lives beside the chip tests because the rule it guards is about the chip's
/// text: the row says "On"/"Off" (never "Enabled"/"Disabled", which VoiceOver
/// uses for an unavailable control) and appends the chip's state unless the
/// chip only repeats the position.
@Suite("ToggleSettingRow spoken value")
struct ToggleSettingRowAccessibilityValueTests {

    @Test("A row without a chip says only On or Off")
    func positionOnly() {
        #expect(ToggleSettingRow.accessibilityValue(isOn: true, statusText: nil) == "On")
        #expect(ToggleSettingRow.accessibilityValue(isOn: false, statusText: nil) == "Off")
    }

    @Test("The chip's state follows the position")
    func appendsChipState() {
        #expect(ToggleSettingRow.accessibilityValue(isOn: true, statusText: "Listening") == "On, Listening")
        #expect(ToggleSettingRow.accessibilityValue(isOn: false, statusText: "Server off") == "Off, Server off")
    }

    @Test(
        "A chip that repeats the position is not read twice",
        arguments: [(false, "Off"), (false, "off"), (true, "On"), (true, "")]
    )
    func dropsRepeatedState(isOn: Bool, statusText: String) {
        #expect(ToggleSettingRow.accessibilityValue(isOn: isOn, statusText: statusText) == (isOn ? "On" : "Off"))
    }

    @Test("The retired Enabled / Disabled wording never comes back")
    func neverEnabledDisabled() {
        for isOn in [true, false] {
            let value = ToggleSettingRow.accessibilityValue(isOn: isOn, statusText: "Connected")
            #expect(!value.contains("Enabled"))
            #expect(!value.contains("Disabled"))
        }
    }
}
