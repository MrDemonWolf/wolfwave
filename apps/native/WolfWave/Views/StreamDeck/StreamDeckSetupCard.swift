//
//  StreamDeckSetupCard.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-28.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// The three setup steps: install the plugin, connect it, add a key.
///
/// The first two are one button each. Pasting the token by hand still works and
/// lives in the token card below.
struct StreamDeckSetupCard: View {

    // MARK: - Properties

    /// The control token to send. Empty while the Keychain loads.
    let controlToken: String
    /// The port the plugin has to dial.
    let port: UInt16
    /// Whether the shared server is accepting connections.
    let isServerListening: Bool
    /// Live count of connected Stream Deck plugins.
    let controlConnections: Int

    /// Whether Elgato's app is on this Mac. Re-read when WolfWave comes forward,
    /// so installing it is noticed without reopening the pane.
    @State private var hasStreamDeckApp = StreamDeckPluginSetup.streamDeckAppURL != nil
    /// Where the last press of Connect got to.
    @State private var attempt: StreamDeckSetupStatus.Attempt = .none
    /// Bumped per press, so each one gets its own full wait.
    @State private var attemptID = 0
    /// Set when the Stream Deck app could not be opened.
    @State private var openFailed = false

    /// How long a press waits for the plugin before suggesting what to check.
    /// Long enough for the Stream Deck app to launch cold.
    private static let answerTimeout: Duration = .seconds(15)

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: AppConstants.SettingsUI.cardRowSpacing) {
            CardEyebrowHeader("Setting it up", systemImage: "list.number")

            installStep
            Divider()
            connectStep
            Divider()
            step(3, title: "Add a key", detail: "Drag any WolfWave key onto a page in the Stream Deck app.") {
                EmptyView()
            }

            if openFailed {
                CalloutBanner(
                    "Open the Stream Deck app yourself, then try again.",
                    title: "Couldn't open Stream Deck",
                    style: .error,
                    systemImage: "exclamationmark.octagon"
                )
            }

            HintRow(
                "No Stream Deck hardware? The Stream Deck mobile app gives you six keys for free.",
                systemImage: "iphone"
            )

            OpenInBrowserButton(
                urlString: AppConstants.URLs.streamDeckGuide,
                title: "Stream Deck Setup Guide",
                accessibilityLabel: "Open the Stream Deck setup guide",
                accessibilityIdentifier: "streamDeckDocsButton"
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hasStreamDeckApp = StreamDeckPluginSetup.streamDeckAppURL != nil
        }
        .onChange(of: controlConnections) { _, count in
            // A later disconnect should offer Connect again, not an old timeout.
            if count > 0 { attempt = .none }
        }
        .task(id: attemptID) {
            guard attempt == .waiting else { return }
            do { try await Task.sleep(for: Self.answerTimeout) } catch { return }
            if attempt == .waiting { attempt = .noAnswer }
        }
    }

    // MARK: - Install

    private var installStatus: StreamDeckSetupStatus.Install {
        StreamDeckSetupStatus.install(
            hasStreamDeckApp: hasStreamDeckApp,
            hasBundledPlugin: StreamDeckPluginSetup.bundledPluginURL != nil
        )
    }

    @ViewBuilder
    private var installStep: some View {
        switch installStatus {
        case .needsStreamDeckApp:
            step(1, title: "Install the plugin", detail: "First, get the free Stream Deck app from Elgato.") {
                OpenInBrowserButton(
                    urlString: AppConstants.URLs.streamDeckDownloads,
                    title: "Get Stream Deck",
                    accessibilityLabel: "Get Stream Deck from Elgato",
                    accessibilityIdentifier: "streamDeckGetAppButton"
                )
            }
        case .needsManualBuild:
            step(1, title: "Install the plugin", detail: "This build doesn't include the plugin. The guide below shows how to build it.") {
                EmptyView()
            }
        case .available:
            step(1, title: "Install the plugin", detail: "The Stream Deck app opens and asks you to confirm. Do this again after a WolfWave update to get the newest keys.") {
                AsyncActionButton(
                    title: "Install Plugin",
                    showsSuccess: false,
                    accessibilityIdentifier: "streamDeckInstallPluginButton"
                ) {
                    try await handOver { try await StreamDeckPluginSetup.install() }
                }
            }
        }
    }

    // MARK: - Connect

    private var connectStatus: StreamDeckSetupStatus.Connect {
        StreamDeckSetupStatus.connect(
            hasStreamDeckApp: hasStreamDeckApp,
            isServerListening: isServerListening,
            controlConnections: controlConnections,
            attempt: attempt
        )
    }

    private var connectDetail: String {
        switch connectStatus {
        case .needsStreamDeckApp, .available:
            "Sends the token and port to the plugin, so there's nothing to paste."
        case .serverNotReady:
            "Turn on Stream Widgets first. Stream Deck and your overlay share that connection."
        case .waiting:
            "Waiting for the plugin to connect…"
        case .noAnswer:
            "The plugin didn't connect. Check that it's installed, then try again or paste the token below."
        case .connected:
            "Your Stream Deck is connected to WolfWave."
        }
    }

    private var connectStep: some View {
        step(2, title: "Connect", detail: connectDetail) {
            if connectStatus == .connected {
                StatusChip(text: "Connected", color: DSColor.success, systemImage: StatusChip.StateGlyph.on)
                    .accessibilityIdentifier("streamDeckConnectedChip")
            } else {
                AsyncActionButton(
                    title: "Connect",
                    isDisabled: !canConnect,
                    showsSuccess: false,
                    accessibilityIdentifier: "streamDeckConnectButton"
                ) {
                    try await handOver {
                        try await StreamDeckPluginSetup.connect(token: controlToken, port: port)
                    }
                    attempt = .waiting
                    attemptID += 1
                }
            }
        }
    }

    private var canConnect: Bool {
        guard !controlToken.isEmpty else { return false }
        return connectStatus == .available || connectStatus == .noAnswer
    }

    // MARK: - Private Helpers

    /// Runs a hand-over to the Stream Deck app and shows the callout if it fails.
    private func handOver(_ work: () async throws -> Void) async throws {
        openFailed = false
        do {
            try await work()
        } catch {
            // The error can carry the Connect link, and that holds the token.
            Log.error("StreamDeckSetupCard: Could not hand over to the Stream Deck app", category: .websocket)
            openFailed = true
            throw error
        }
    }

    /// One numbered step with an optional trailing control.
    private func step(
        _ number: Int,
        title: String,
        detail: String,
        @ViewBuilder trailing: () -> some View
    ) -> some View {
        HStack(alignment: .center, spacing: DSSpace.s4) {
            HStack(alignment: .firstTextBaseline, spacing: DSSpace.s2) {
                Text(verbatim: "\(number).")
                    .font(.system(size: DSFont.Size.base, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: DSDimension.Settings.stepNumberGutter, alignment: .trailing)
                VStack(alignment: .leading, spacing: DSSpace.s0) {
                    Text(title)
                        .font(.system(size: DSFont.Size.base, weight: .medium))
                    Text(detail)
                        .fieldSubtitle()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Read as "1. Install the plugin…" instead of three separate stops.
            .accessibilityElement(children: .combine)
            Spacer(minLength: DSSpace.s2)
            trailing()
        }
    }
}
