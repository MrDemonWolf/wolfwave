//
//  SettingsWindowConfiguratorTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-10-10.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit
import SwiftUI
import Testing
@testable import WolfWave

/// Sidebar-width repair in `SettingsWindowConfigurator`: runs once per window, tolerates a hidden
/// sidebar and a missing attachment, and repairs a second window independently.
@MainActor
struct SettingsWindowConfiguratorTests {
    @Test("Settings lookup uses its exact identity even when ordered out")
    func findsOnlySettingsWindow() {
        let (unrelated, _) = makeWindow(sidebarWidth: 160)
        let (settings, _) = makeWindow(sidebarWidth: 160)
        settings.identifier = NSUserInterfaceItemIdentifier(WolfWaveApp.settingsWindowID)
        #expect(SettingsWindowConfigurator.settingsWindow(in: [unrelated]) == nil)
        #expect(SettingsWindowConfigurator.settingsWindow(in: [unrelated, settings]) === settings)
        #expect(!settings.isVisible)
    }

    @Test("Restored sidebar width is repaired only once per window")
    func initialWidthRepairDoesNotFightLaterLayout() {
        let (window, split) = makeWindow(sidebarWidth: 160)
        let coordinator = SettingsWindowConfigurator.Coordinator()

        coordinator.configure(window, visibility: .all)
        #expect(abs(split.arrangedSubviews[0].frame.width - AppConstants.SettingsUI.sidebarWidth) < 1)
        #expect(split.autosaveName == nil)
        #expect(window.titleVisibility == .visible)
        #expect(window.titlebarAppearsTransparent)

        split.setPosition(100, ofDividerAt: 0)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = false
        coordinator.configure(window, visibility: .all)
        #expect(abs(split.arrangedSubviews[0].frame.width - 100) < 1)
        #expect(window.titleVisibility == .visible)
        #expect(window.titlebarAppearsTransparent)
    }

    @Test("An already-correct width also completes the initial repair")
    func correctInitialWidthIsNotRepinnedLater() {
        let (window, split) = makeWindow(sidebarWidth: AppConstants.SettingsUI.sidebarWidth)
        let coordinator = SettingsWindowConfigurator.Coordinator()
        coordinator.configure(window, visibility: .all)

        split.setPosition(100, ofDividerAt: 0)
        coordinator.configure(window, visibility: .all)
        #expect(abs(split.arrangedSubviews[0].frame.width - 100) < 1)
    }

    @Test("A hidden sidebar repairs only on its first visible layout", arguments: [CGFloat(0), CGFloat(160)])
    func hiddenSidebarWaitsForFirstVisibleLayout(initialWidth: CGFloat) {
        let (window, split) = makeWindow(sidebarWidth: initialWidth)
        let coordinator = SettingsWindowConfigurator.Coordinator()
        coordinator.configure(window, visibility: .detailOnly)
        #expect(abs(split.arrangedSubviews[0].frame.width - initialWidth) < 1)

        split.setPosition(160, ofDividerAt: 0)
        coordinator.configure(window, visibility: .all)
        #expect(abs(split.arrangedSubviews[0].frame.width - AppConstants.SettingsUI.sidebarWidth) < 1)
    }

    @Test("Missing attachment retries and a different window repairs independently")
    func repairsEachHostingWindow() {
        let coordinator = SettingsWindowConfigurator.Coordinator()
        coordinator.configure(nil, visibility: .all)
        let (firstWindow, firstSplit) = makeWindow(sidebarWidth: 160)
        firstWindow.contentView = NSView(frame: firstSplit.frame)
        coordinator.configure(firstWindow, visibility: .all)
        firstWindow.contentView = firstSplit
        coordinator.configure(firstWindow, visibility: .all)
        #expect(abs(firstSplit.arrangedSubviews[0].frame.width - AppConstants.SettingsUI.sidebarWidth) < 1)

        let (nextWindow, split) = makeWindow(sidebarWidth: 140)
        coordinator.configure(nextWindow, visibility: .all)
        #expect(abs(split.arrangedSubviews[0].frame.width - AppConstants.SettingsUI.sidebarWidth) < 1)
    }

    /// An offscreen window holding a two-pane vertical split view whose first divider sits at
    /// `sidebarWidth`.
    private func makeWindow(sidebarWidth: CGFloat) -> (NSWindow, NSSplitView) {
        let frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let split = NSSplitView(frame: frame)
        split.isVertical = true
        split.addArrangedSubview(NSView(frame: frame))
        split.addArrangedSubview(NSView(frame: frame))
        window.contentView = split
        split.adjustSubviews()
        split.setPosition(sidebarWidth, ofDividerAt: 0)
        return (window, split)
    }
}

/// The Menu Bar Only rule for "an app window is open", which decides whether the app stays
/// `.regular` (Dock icon, Cmd-Tab, main menu) or drops to `.accessory`. Tested as a pure
/// truth table so it never has to drive real windows or the activation policy.
@MainActor
struct MenuOnlyOpenWindowTests {
    /// Window levels the rule distinguishes. A plain enum so test arguments stay `Sendable`.
    enum LevelKind: Sendable {
        case normal, floating, modalPanel

        var level: NSWindow.Level {
            switch self {
            case .normal: return .normal
            case .floating: return .floating
            case .modalPanel: return .modalPanel
            }
        }
    }

    @Test(
        "A window counts only when key-capable, on screen or minimized, and normal or floating",
        arguments: [
            // canBecomeKey, isVisible, isMiniaturized, level, expected
            (true, true, false, LevelKind.normal, true),
            (true, true, false, LevelKind.floating, true),
            (true, false, true, LevelKind.normal, true),
            (true, false, true, LevelKind.floating, true),
            (true, false, false, LevelKind.normal, false),
            (true, false, false, LevelKind.floating, false),
            (false, true, false, LevelKind.normal, false),
            (false, false, true, LevelKind.floating, false),
            (true, true, false, LevelKind.modalPanel, false),
            (true, false, true, LevelKind.modalPanel, false)
        ]
    )
    func truthTable(
        canBecomeKey: Bool, isVisible: Bool, isMiniaturized: Bool, kind: LevelKind, expected: Bool
    ) {
        let result = AppDelegate.countsAsOpenAppWindow(
            canBecomeKey: canBecomeKey,
            isVisible: isVisible,
            isMiniaturized: isMiniaturized,
            level: kind.level
        )
        #expect(result == expected)
    }
}

@Suite("Bring a window to the front")
@MainActor
struct BringToFrontInputTests {

    @Test("Re-raising stops only for input that came after the window opened", arguments: [
        // seconds since each input, seconds since open, expected
        ([0.1, 60, 60], 0.4, true),
        ([60, 60, 0.3], 0.4, true),
        ([0.5, 60, 60], 0.4, false),
        ([60, 60, 60], 1.0, false)
    ])
    func userActed(sinceInput: [Double], sinceOpen: Double, expected: Bool) {
        #expect(AppDelegate.userActed(secondsSinceInput: sinceInput, secondsSinceOpen: sinceOpen) == expected)
    }
}
