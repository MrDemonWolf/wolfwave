//
//  AppVisibilitySettingsView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-01-13.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// App visibility settings interface for controlling dock and menu bar presence.
///
/// One grouped card, stacked top-to-bottom: a Launch-at-Login checkbox and a
/// native macOS radio group for the display mode. The radio group uses
/// `.pickerStyle(.radioGroup)`: the AppKit-native control HIG recommends for a
/// persistent two-to-five-option choice (radios "display settings"; segmented
/// controls "initiate an action"). This replaced an earlier hand-rolled two
/// column card layout that cramped the radios.
struct AppVisibilitySettingsView: View {
    // MARK: - User Settings

    /// Display mode string (`AppConstants.DockVisibility`). Every write here is
    /// paired with `applyDockVisibility` so `AppDelegate` updates the
    /// activation policy.
    @AppStorage(AppConstants.UserDefaults.dockVisibility)
    private var dockVisibility = AppConstants.DockVisibility.default

    /// Mirror of the login-item state. The source of truth is `SMAppService`
    /// (via `LaunchAtLoginService`); `syncLoginItemState()` corrects drift.
    @AppStorage(AppConstants.UserDefaults.launchAtLogin)
    private var launchAtLogin = false

    // MARK: - Local State

    /// Set when a Launch-at-Login registration was accepted but is waiting on the
    /// user's approval in System Settings → General → Login Items. Drives the
    /// "Approve in Login Items" affordance; the toggle stays on.
    @State private var loginItemNeedsApproval = false
    /// Message from a failed registration, shown with an "Open Login Items"
    /// button. Cleared by the next successful attempt.
    @State private var launchAtLoginError: String?

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s6) {
            SectionHeaderWithStatus(
                title: "App Visibility",
                subtitle: "Control how WolfWave appears in your Dock and menu bar.",
                prominence: .section
            )

            // Startup + Display Mode, stacked in one grouped card
            VStack(alignment: .leading, spacing: DSSpace.s4) {
                startupGroup

                Divider()

                displayModeGroup
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()

            // Menu Bar Only Info Notice
            if dockVisibility == AppConstants.DockVisibility.menuOnly {
                CalloutBanner(
                    "The app will temporarily appear in the Dock while the settings window is open.",
                    style: .info
                )
            }
        }
        .onAppear {
            syncLoginItemState()
            // If launch at login is on but dockOnly was persisted externally, correct it
            if launchAtLogin && dockVisibility == AppConstants.DockVisibility.dockOnly {
                dockVisibility = AppConstants.DockVisibility.default
                applyDockVisibility(AppConstants.DockVisibility.default)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Re-read after the user returns from System Settings → Login Items so
            // the approval banner clears once they've approved (or appears if they
            // revoked) instead of staying stale until the next onAppear.
            syncLoginItemState()
        }
    }

    /// Re-reads the live `SMAppService` registration and approval state, keeping
    /// the toggle and the "approve in Login Items" banner in sync. Shared by
    /// `onAppear` and the app-became-active refresh.
    private func syncLoginItemState() {
        let actual = LaunchAtLoginService.isEnabled
        if launchAtLogin != actual { launchAtLogin = actual }
        // Reflect a still-pending approval the user may not have completed.
        loginItemNeedsApproval = LaunchAtLoginService.requiresApproval
    }

    // MARK: - Groups

    /// Launch-at-Login checkbox with a one-line explanation underneath.
    private var startupGroup: some View {
        VStack(alignment: .leading, spacing: DSSpace.s2) {
            Text("Startup")
                .sectionEyebrow()

            ToggleSettingRow(
                title: "Launch at Login",
                subtitle: "Starts WolfWave when you log in.",
                isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        let result = Self.requestLaunchAtLogin(newValue)
                        launchAtLoginError = result.error
                        let outcome = result.outcome
                        switch outcome {
                        case .failure:
                            // SMAppService threw; leave the toggle where it was.
                            return
                        case .requiresApproval:
                            // Registration was accepted but is pending the user's
                            // approval in Login Items. Keep the toggle ON (the user
                            // opted in) and surface the approval affordance.
                            loginItemNeedsApproval = true
                        case .success:
                            loginItemNeedsApproval = false
                        }
                        launchAtLogin = newValue
                        // Dock Only is incompatible with launch at login,
                        // switch to Menu Bar + Dock so the app is always reachable.
                        if newValue && dockVisibility == AppConstants.DockVisibility.dockOnly {
                            dockVisibility = AppConstants.DockVisibility.default
                            applyDockVisibility(AppConstants.DockVisibility.default)
                        }
                    }
                ),
                accessibilityLabel: "Launch at Login",
                accessibilityIdentifier: "launchAtLoginToggle",
                accessibilityHint: "Starts WolfWave automatically when you log in to your Mac"
            )

            if let launchAtLoginError {
                CalloutBanner(launchAtLoginError, style: .warning) {
                    Button("Open Login Items") {
                        LaunchAtLoginService.openLoginItemsSettings()
                    }
                    .buttonStyle(.bordered)
                    .pointerCursor()
                }
            }

            if loginItemNeedsApproval {
                CalloutBanner(
                    "macOS needs you to approve WolfWave in Login Items before it can start at login.",
                    style: .info
                ) {
                    Button("Approve in Login Items\u{2026}") {
                        LaunchAtLoginService.openLoginItemsSettings()
                    }
                    .buttonStyle(.bordered)
                    .pointerCursor()
                    .accessibilityIdentifier("approveLoginItemButton")
                }
            }
        }
    }

    /// A stored display mode the radio group can actually select. Anything else
    /// renders as the default, so a hand-edited plist cannot hand the picker a
    /// tag it does not have.
    private static func displayMode(_ stored: String) -> String {
        switch stored {
        case AppConstants.DockVisibility.menuOnly,
             AppConstants.DockVisibility.dockOnly,
             AppConstants.DockVisibility.both:
            return stored
        default:
            return AppConstants.DockVisibility.default
        }
    }

    /// Native radio group for where WolfWave lives. "Dock Only" disables itself
    /// while Launch at Login is on so the app is always reachable, with a
    /// persistent secondary caption under the radios saying why.
    private var displayModeGroup: some View {
        VStack(alignment: .leading, spacing: DSSpace.s2) {
            Text("Display mode")
                .sectionEyebrow()

            Picker("Display Mode", selection: Binding(
                get: { Self.displayMode(dockVisibility) },
                set: { newValue in
                    // Defensive: never land on Dock Only while Launch at Login is on.
                    if newValue == AppConstants.DockVisibility.dockOnly && launchAtLogin { return }
                    dockVisibility = newValue
                    applyDockVisibility(newValue)
                }
            )) {
                // `.tag()` stays the outermost modifier on each row. Modifiers
                // applied after a tag can swallow the tag preference, leaving the
                // Picker selection unbound (radios render but never reflect state).
                Text("Dock and Menu Bar")
                    .accessibilityIdentifier("dockVisibility_both")
                    .tag(AppConstants.DockVisibility.default)
                Text("Menu Bar Only")
                    .accessibilityIdentifier("dockVisibility_menuOnly")
                    .tag(AppConstants.DockVisibility.menuOnly)
                Text("Dock Only")
                    .accessibilityIdentifier("dockVisibility_dockOnly")
                    .disabled(launchAtLogin)
                    .tag(AppConstants.DockVisibility.dockOnly)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            .accessibilityLabel("Display Mode")
            .accessibilityIdentifier("dockVisibilityPicker")

            // A standing explanation for the disabled radio, not an alert, so it
            // is a plain caption. Callouts stay for the login-item error and
            // approval states, which ask the user to act.
            if launchAtLogin && dockVisibility != AppConstants.DockVisibility.dockOnly {
                Text(
                    "\"Dock Only\" is unavailable while Launch at Login is on. "
                        + "The menu bar icon must always be reachable."
                )
                .fieldSubtitle()
            }
        }
    }

    // MARK: - Helpers

    /// Registers or unregisters the login item and maps a failure to the
    /// user-facing message. Static with an injectable `register` so tests can
    /// cover each outcome without touching `SMAppService`.
    ///
    /// - Parameters:
    ///   - enabled: Desired login-item state.
    ///   - register: The registration call; defaults to `LaunchAtLoginService.setEnabled`.
    /// - Returns: The outcome, plus an error message only for `.failure`.
    static func requestLaunchAtLogin(
        _ enabled: Bool,
        register: @MainActor (Bool) -> LaunchAtLoginService.RegistrationOutcome = LaunchAtLoginService.setEnabled
    ) -> (outcome: LaunchAtLoginService.RegistrationOutcome, error: String?) {
        let outcome = register(enabled)
        return (outcome, outcome == .failure
            ? LaunchAtLoginService.registrationFailureMessage
            : nil)
    }

    /// Posts a `dockVisibilityChanged` notification so `AppDelegate` updates
    /// the `NSApp.activationPolicy` and menu-bar visibility.
    ///
    /// - Parameter mode: One of `AppConstants.DockVisibility.menuOnly`,
    ///   `.dockOnly`, or `.both`.
    private func applyDockVisibility(_ mode: String) {
        NotificationCenter.default.postDockVisibility(mode: mode)
    }
}

// MARK: - Preview

#Preview("Dock and Menu Bar") {
    @Previewable @AppStorage(AppConstants.UserDefaults.dockVisibility) var dockVisibility = "both"

    AppVisibilitySettingsView()
        .padding()
        .frame(width: 600)
}
#Preview("Menu Bar Only") {
    @Previewable @AppStorage(AppConstants.UserDefaults.dockVisibility) var dockVisibility = "menuOnly"

    AppVisibilitySettingsView()
        .padding()
        .frame(width: 600)
}

#Preview("Dock Only") {
    @Previewable @AppStorage(AppConstants.UserDefaults.dockVisibility) var dockVisibility = "dockOnly"

    AppVisibilitySettingsView()
        .padding()
        .frame(width: 600)
}
