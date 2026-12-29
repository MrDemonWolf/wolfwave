//
//  AppDelegate+Windows.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-04-03.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit
import SwiftUI

// MARK: - Menu Actions (Window Entry Points)

extension AppDelegate {

    /// Opens or brings the Settings window to the front.
    ///
    /// Settings is a SwiftUI `Window(_:id:)` scene (`WolfWaveApp.body`), so SwiftUI
    /// creates, reuses, and tears down the window. Existing windows are restored
    /// and fronted directly; new windows use the App's public `openWindow` action.
    /// The request stays pending until the real window attaches.
    ///
    /// The single entry point for every Settings open: tray, Dock, Cmd-comma,
    /// Dock reopen, deep links, and the Twitch re-auth path.
    ///
    /// When switching from menu-only mode, the activation policy change is
    /// asynchronous, so the hand-off is deferred to the next run-loop tick. That
    /// gives macOS time to register the app as a regular (Dock-visible) process
    /// and avoids "layoutSubtreeIfNeeded on a view already being laid out"
    /// warnings from posting during status-item menu tracking.
    @objc func openSettings() {
        openAfterMenuCloses {
            if SettingsWindowConfigurator.settingsWindow() != nil {
                Self.bringToFront(windowID: WolfWaveApp.settingsWindowID)
            } else {
                SettingsNavigation.shared.requestOpen()
            }
        }
    }

    /// Ends menu tracking, gives a menu-only app its Dock icon while the window
    /// is open, then runs `open` on the next run-loop tick.
    private func openAfterMenuCloses(_ open: @escaping @MainActor () -> Void) {
        statusItem?.menu?.cancelTracking()

        if currentDockVisibilityMode == AppConstants.DockVisibility.menuOnly {
            NSApp.setActivationPolicy(.regular)
        }

        RunLoop.main.perform {
            MainActor.assumeIsolated { open() }
        }
    }

    /// Opens or fronts the Request Queue window (a single-instance SwiftUI
    /// `Window` scene). Same activation dance as ``openSettings()``: menu-only
    /// mode becomes Dock-visible while the window is open, and the window-close
    /// observer drops back once no app window remains.
    @objc func openRequestQueue() {
        openAfterMenuCloses { RequestQueueWindow.shared.requestOpen() }
    }

    /// The pending re-raises, so a newer window cancels an older one's.
    private static var raiseTask: Task<Void, Never>?

    /// Puts a window the user just opened above other apps' windows.
    ///
    /// Raising it once is not enough in menu-only mode: macOS hands focus back to
    /// the previous app as the status menu closes, and that can land after the
    /// raise and leave the window behind. Raise it again while that settles, but
    /// stop as soon as the user clicks or types: from then on, another app being
    /// in front is their choice.
    ///
    /// - Parameter windowID: The window's identifier. For a SwiftUI scene, its ID.
    static func bringToFront(windowID: String) {
        func raise(ifVisible: Bool) {
            guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == windowID }) else { return }
            // Not visible on a retry means still opening, closed, or minimized.
            if ifVisible, !window.isVisible { return }
            if window.isMiniaturized { window.deminiaturize(nil) }
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }

        raiseTask?.cancel()
        let opened = ProcessInfo.processInfo.systemUptime
        NSApp.activate()
        raise(ifVisible: false)
        raiseTask = Task {
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(200))
                let sinceInput = [CGEventType.leftMouseDown, .rightMouseDown, .keyDown].map {
                    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
                }
                guard !Task.isCancelled, !userActed(
                    secondsSinceInput: sinceInput,
                    secondsSinceOpen: ProcessInfo.processInfo.systemUptime - opened
                ) else { return }
                if !NSApp.isActive { raise(ifVisible: true) }
            }
        }
    }

    /// Whether any input landed after the window opened. The click or key that
    /// opened it is older than the open, so it does not count.
    static func userActed(secondsSinceInput: [TimeInterval], secondsSinceOpen: TimeInterval) -> Bool {
        secondsSinceInput.contains { $0 < secondsSinceOpen }
    }

    /// Opens Settings at a specific pane (and optional section). Works whether
    /// the window is closed or already open on another pane: `SettingsView`
    /// observes `SettingsNavigation.shared.pending`.
    func navigateSettings(to deepLink: SettingsDeepLink) {
        SettingsNavigation.shared.pending = deepLink
        openSettings()
    }

    /// `wolfwave://settings/<pane>[/<section>]` entry point. Registered via
    /// `CFBundleURLTypes` in `Info.plist`. Only the first URL is honoured;
    /// anything malformed lands on General (see `SettingsDeepLink.parse`).
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        let link = SettingsDeepLink.parse(url)
        // Only the resolved slugs are logged; the raw URL is caller-controlled.
        Log.info("Settings deep link", fields: ["pane": link.pane.slug, "section": link.section ?? "-"])
        navigateSettings(to: link)
    }

    /// Shows the system standard About panel from the menu bar.
    ///
    /// About lives in two surfaces with intentionally different presentations:
    /// the menu bar opens the native, compact `NSApplication` panel here;
    /// the Settings sidebar shows the rich `AboutSettingsView` card layout.
    /// Both pull identity, version, and legal strings from `AboutCopy` so they
    /// stay in sync. Deferred past the menu-tracking pass to avoid AppKit
    /// "layoutSubtreeIfNeeded" warnings.
    @objc func showAbout() {
        openAfterMenuCloses {
            let alreadyVisible = NSApp.windows.filter(\.isVisible)
            NSApp.orderFrontStandardAboutPanel(options: AboutCopy.standardAboutPanelOptions())
            // AppKit owns the panel and never hands it back, so tag the window
            // that just appeared. One that was already open keeps its tag.
            let id = NSUserInterfaceItemIdentifier(AppConstants.WindowID.about)
            if let panel = NSApp.windows.first(where: { $0.isVisible && !alreadyVisible.contains($0) }) {
                NSApp.windows.filter { $0.identifier == id }.forEach { $0.identifier = nil }
                panel.identifier = id
            }
            Self.bringToFront(windowID: AppConstants.WindowID.about)
        }
    }
}

// MARK: - Dock Visibility Management

extension AppDelegate {

    /// Applies the stored dock visibility mode on launch. Runs after the
    /// status item exists, so menu-only can show it and dock-only can hide it.
    func applyInitialDockVisibility() {
        applyDockVisibility(currentDockVisibilityMode)
    }

    /// True while a key-capable app window is open, including when minimized.
    ///
    /// Single source for the menu-only activation-policy decision so the initial
    /// apply and the window-close restore never diverge on what counts as a
    /// "visible" window.
    private var hasOpenAppWindow: Bool {
        NSApp.windows.contains { window in
            Self.countsAsOpenAppWindow(
                canBecomeKey: window.canBecomeKey,
                isVisible: window.isVisible,
                isMiniaturized: window.isMiniaturized,
                level: window.level
            )
        }
    }

    /// Whether a window with these properties keeps the app `.regular` in
    /// Menu Bar Only mode.
    ///
    /// Pure so the rule is unit-testable without driving real windows.
    /// - A window must be able to become key, which excludes windows that can
    ///   never take focus (borderless overlays and other non-activating chrome).
    /// - It must be on screen or minimized. A minimized window is not visible,
    ///   but dropping to `.accessory` would remove it from the Dock and Cmd-Tab,
    ///   so it could never be restored.
    /// - Its level must be `.normal` or `.floating`. The floating level is the
    ///   always-on-top Request Queue window; higher levels (panels, menus,
    ///   popups) never count.
    ///
    /// - Parameters:
    ///   - canBecomeKey: `NSWindow.canBecomeKey`.
    ///   - isVisible: `NSWindow.isVisible`.
    ///   - isMiniaturized: `NSWindow.isMiniaturized`.
    ///   - level: `NSWindow.level`.
    static func countsAsOpenAppWindow(
        canBecomeKey: Bool,
        isVisible: Bool,
        isMiniaturized: Bool,
        level: NSWindow.Level
    ) -> Bool {
        canBecomeKey && (isVisible || isMiniaturized) && (level == .normal || level == .floating)
    }

    /// Sets activation policy and status item visibility based on the given mode.
    ///
    /// Menu-only keeps the app `.regular` while an app window is open
    /// (so Settings stays reachable in Cmd-Tab and owns a main menu) and drops
    /// to `.accessory` otherwise. An unrecognised mode behaves like `both`.
    ///
    /// - Parameter mode: An `AppConstants.DockVisibility` raw string.
    func applyDockVisibility(_ mode: String) {
        switch mode {
        case AppConstants.DockVisibility.menuOnly:
            statusItem?.isVisible = true
            NSApp.setActivationPolicy(hasOpenAppWindow ? .regular : .accessory)
        case AppConstants.DockVisibility.dockOnly:
            NSApp.setActivationPolicy(.regular)
            statusItem?.isVisible = false
        case AppConstants.DockVisibility.both:
            NSApp.setActivationPolicy(.regular)
            statusItem?.isVisible = true
        default:
            NSApp.setActivationPolicy(.regular)
            statusItem?.isVisible = true
        }
    }

    /// Hides the dock icon if menu-only mode is active and no app windows remain open.
    func restoreMenuOnlyIfNeeded() {
        guard currentDockVisibilityMode == AppConstants.DockVisibility.menuOnly else { return }

        // `willCloseNotification` fires before AppKit marks the window hidden,
        // so check visibility only after the close pass has completed.
        // Deferring also avoids layout warnings from changing policy mid-close.
        RunLoop.main.perform { [weak self] in
            MainActor.assumeIsolated {
                guard let self,
                      self.currentDockVisibilityMode == AppConstants.DockVisibility.menuOnly,
                      !self.hasOpenAppWindow else { return }
                _ = NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}

// MARK: - What's New

extension AppDelegate {

    /// Auto-shows the What's New sheet once per *feature* release for returning
    /// users. Gated on `whatsNewVersion` (bumped only when there are new
    /// features), so patch/bug-fix updates never trigger it.
    ///
    /// A first install is skipped without being marked seen; the version is
    /// recorded only when the window actually shows. The one-second delay lets
    /// launch windows settle before this one appears.
    func checkWhatsNew() {
        let featureVersion = AppConstants.AppInfo.whatsNewVersion
        let lastSeen = Preferences.lastSeenWhatsNewVersion

        guard lastSeen != featureVersion else { return }

        // Don't show on first install (onboarding handles that)
        guard Preferences.hasCompletedOnboarding else { return }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.showWhatsNew()
        }
    }

    /// Presents the What's New window and marks the feature version as seen.
    /// Fronts the existing window instead of opening a second one. Also the
    /// target of the manual "What's New" menu item, which bypasses the gate.
    func showWhatsNew() {
        openAfterMenuCloses { [weak self] in self?.presentWhatsNew() }
    }

    private func presentWhatsNew() {
        if let existing = whatsNewWindow, existing.isVisible {
            Self.bringToFront(windowID: AppConstants.WindowID.whatsNew)
            return
        }

        // `dismiss` does nothing in an AppKit-hosted window, so hand the view a
        // closure that closes it. `windowWillClose` clears `whatsNewWindow`.
        let whatsNewView = WhatsNewView(onClose: { [weak self] in
            self?.whatsNewWindow?.close()
        })
        let hostingController = NSHostingController(rootView: whatsNewView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "What's New"
        window.identifier = NSUserInterfaceItemIdentifier(AppConstants.WindowID.whatsNew)
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(
            width: DSDimension.WhatsNew.windowWidth,
            height: DSDimension.WhatsNew.windowHeight
        ))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        whatsNewWindow = window
        Self.bringToFront(windowID: AppConstants.WindowID.whatsNew)
        Preferences.setLastSeenWhatsNewVersion(AppConstants.AppInfo.whatsNewVersion)
    }
}

// MARK: - Onboarding Window

extension AppDelegate {

    /// Shows the first-launch onboarding wizard, or brings it forward if already visible.
    ///
    /// Forces `.regular` activation so the wizard has a Dock icon and can take
    /// focus even in menu-only mode; `restoreMenuOnlyIfNeeded()` drops back to
    /// `.accessory` when it closes. Centers on the main screen and fades in.
    func showOnboarding() {
        if let existing = onboardingWindow, existing.isVisible {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let onboardingView = OnboardingView(onComplete: { [weak self] in
            self?.dismissOnboarding()
        })

        // Same store redirect the Settings scene applies (see `WolfWaveApp.body`):
        // onboarding writes real preferences, and under a test harness those must
        // land in the isolated suite rather than the live domain.
        let hosting = NSHostingController(
            rootView: onboardingView.defaultAppStorage(DefaultsStore.store)
        )
        let frame = CGRect(
            x: 0, y: 0,
            width: AppConstants.OnboardingUI.windowWidth,
            height: AppConstants.OnboardingUI.windowHeight
        )
        let style: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
        let window = NSWindow(
            contentRect: frame,
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        // Assigning the hosting controller makes hosting.view the window's
        // contentView. Do NOT disable autoresizing or add identity constraints.
        // AppKit uses the autoresizing mask to keep the hosting view filling
        // the window. Disabling it left the view inset inside the window and
        // broke both the unified titlebar look and List hit-testing.
        window.contentViewController = hosting
        window.title = "Welcome to WolfWave"
        // Stable handle for the UI tests. The title is user-facing copy and the
        // Settings window is already addressed by its scene id, so matching this
        // one on its title would have made a copy edit break the suite.
        window.identifier = NSUserInterfaceItemIdentifier(AppConstants.WindowID.onboarding)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]

        NSApp.setActivationPolicy(.regular)
        onboardingWindow = window

        if let screen = NSScreen.main {
            let screenFrame = screen.visibleFrame
            let x = screenFrame.midX - frame.width / 2
            let y = screenFrame.midY - frame.height / 2
            window.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            window.center()
        }

        window.alphaValue = 0
        showWindow(onboardingWindow)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().alphaValue = 1
        }
    }

    /// Dismisses the onboarding window with a fade-out animation.
    ///
    /// After the window closes it starts the boot-time Twitch token validation,
    /// which launch skipped while onboarding was pending.
    func dismissOnboarding() {
        Task { @MainActor [weak self] in
            guard let self, let window = self.onboardingWindow else { return }

            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                window.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    window.close()

                    Task { [weak self] in
                        await self?.validateTwitchTokenOnBoot()
                    }

                    Log.info("AppDelegate: Onboarding dismissed, transitioning to normal app state", category: .app)
                }
            })
        }
    }
}

// MARK: - NSWindowDelegate

extension AppDelegate: NSWindowDelegate {

    /// Handles cleanup when an AppDelegate-owned window closes (onboarding or
    /// whatsNew). The Settings window is owned by SwiftUI's `Window` scene, so
    /// its close is handled by the global `NSWindow.willCloseNotification`
    /// observer in `AppDelegate+Services`, not here.
    ///
    /// The reference is cleared and the menu-only policy re-checked on the next
    /// main-actor turn, after the window has actually left the screen, so
    /// `hasOpenAppWindow` no longer counts it.
    public func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }

        if window === onboardingWindow {
            if OnboardingViewModel.hasCompletedOnboarding == false {
                Log.info(
                    "AppDelegate: Onboarding window closed before completion, will show again on next launch",
                    category: .app)
            }
            Task { @MainActor [weak self] in
                self?.onboardingWindow = nil
                self?.restoreMenuOnlyIfNeeded()
            }
        } else if window === whatsNewWindow {
            Task { @MainActor [weak self] in
                self?.whatsNewWindow = nil
                self?.restoreMenuOnlyIfNeeded()
            }
        }
    }
}

// MARK: - Window Helpers

extension AppDelegate {

    /// Activates the app and brings the window forward.
    ///
    /// - Important: Callers invoked from `NSStatusItem` menu tracking or any other
    ///   AppKit layout pass must defer to the next runloop tick (e.g. via
    ///   `RunLoop.main.perform`) before calling this, otherwise AppKit logs
    ///   "layoutSubtreeIfNeeded on a view already being laid out".
    func showWindow(_ window: NSWindow?) {
        window?.level = .normal
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
