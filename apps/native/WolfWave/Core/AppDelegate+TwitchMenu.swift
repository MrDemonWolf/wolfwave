//
//  AppDelegate+TwitchMenu.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-02.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit

// MARK: - Twitch Tray Actions

/// Twitch actions started from the menu bar, which has no window to hold an
/// error banner, so a refusal is shown as an alert instead.
extension AppDelegate {

    /// Leaves the Twitch channel for a tray action, and tells the user when the
    /// service refuses.
    ///
    /// The refusal is the same one the Settings pane shows (usually: channel-point
    /// requests are still waiting), built by the same view-model helper so the
    /// two surfaces cannot disagree. Without this the tray did nothing at all.
    ///
    /// - Parameter service: The connected Twitch service.
    /// - Returns: `true` when the channel was left.
    @discardableResult
    func leaveTwitchChannelFromMenu(_ service: TwitchChatService) async -> Bool {
        if await service.leaveChannel() { return true }
        let failure = await TwitchViewModel.refusedTeardownFailure(for: .leaveChannel, service: service)
        showTwitchFailureAlert(failure)
        return false
    }

    /// Shows a modal alert for a failure raised from the tray, which has no
    /// window to hold a banner. A Learn More button opens the failure's docs
    /// section when it has one.
    func showTwitchFailureAlert(_ failure: UserFacingError) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = failure.title
        alert.informativeText = failure.message
        alert.addButton(withTitle: "OK")
        var docsAnchor: String?
        for case .openDocs(let anchor) in failure.resolvedActions {
            docsAnchor = anchor
        }
        if docsAnchor != nil {
            alert.addButton(withTitle: "Learn More")
        }
        NSApp.activate()
        let response = alert.runModal()
        if response == .alertSecondButtonReturn, let docsAnchor {
            ExternalLink.open(TwitchViewModel.Failure.docsURL(anchor: docsAnchor))
        }
    }
}
