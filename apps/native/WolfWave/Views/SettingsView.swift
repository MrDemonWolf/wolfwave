//
//  SettingsView.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-01-08.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit
import SwiftUI

/// Root of the Settings window: a `NavigationSplitView` with the grouped
/// sidebar (`SettingsSidebarView`) and one detail pane per `SettingsSection`.
///
/// Responsibilities beyond routing:
/// - Owns the Settings-scoped Twitch OAuth presentation (`twitchOAuthOwner`)
///   and cancels an in-flight sign-in when the user leaves the Twitch pane or
///   closes the window.
/// - Consumes `wolfwave://settings/...` deep links from `SettingsNavigation`
///   through a single `ScrollViewReader` that wraps every pane.
/// - Hosts the type-to-confirm factory reset alert and runs the reset itself
///   (`performResetSettings`), including the relaunch.
/// - Applies window chrome through `SettingsWindowConfigurator`.
///
/// Most panes render inside `standardDetailScroll`; General, Song Requests,
/// History & Stats, and (DEBUG) Debug own their own scroll layout and are
/// routed directly by `detailPane`.
struct SettingsView: View {
    // MARK: - Settings Section Enum
    
    /// Navigation sections in the settings sidebar.
    ///
    /// `nonisolated` so the pure deep-link parser (`SettingsDeepLink`) and its
    /// tests can use it off the main actor.
    nonisolated enum SettingsSection: String, CaseIterable, Identifiable {
        case general = "General"
        case songRequests = "Song Requests"
        case websocket = "Stream Widgets"
        case streamDeck = "Stream Deck"
        case historyStats = "History & Stats"
        case twitchIntegration = "Twitch"
        case discord = "Discord"
        case softwareUpdate = "Software Update"
        case advanced = "Advanced"
        case about = "About"
        #if DEBUG
        case debug = "Debug"
        #endif

        /// The case itself; lets `List(selection:)` and `ForEach` key on the section.
        var id: Self { self }

        /// Stable identifier used in `wolfwave://settings/<slug>` deep links.
        /// Never derive this from `rawValue`: the raw value is the visible
        /// title, and a copy edit must not break every link in the docs.
        var slug: String {
            switch self {
            case .general: return "general"
            case .songRequests: return "song-requests"
            case .websocket: return "stream-widgets"
            case .streamDeck: return "stream-deck"
            case .historyStats: return "history-stats"
            case .twitchIntegration: return "twitch"
            case .discord: return "discord"
            case .softwareUpdate: return "software-update"
            case .advanced: return "advanced"
            case .about: return "about"
            #if DEBUG
            case .debug: return "debug"
            #endif
            }
        }

        /// Reverse of `slug`. Case-insensitive; `nil` for an unknown slug.
        init?(slug: String) {
            let wanted = slug.lowercased()
            guard let match = Self.allCases.first(where: { $0.slug == wanted }) else { return nil }
            self = match
        }

        /// Cases: `.debug` only present in DEBUG builds.
        static var allCases: [SettingsSection] {
            var cases: [SettingsSection] = [
                .general, .songRequests, .websocket, .streamDeck, .historyStats, .twitchIntegration, .discord, .softwareUpdate, .advanced, .about
            ]
            #if DEBUG
            cases.append(.debug)
            #endif
            return cases
        }

        /// SF Symbol name for the sidebar icon (used as fallback when no brand icon exists).
        ///
        /// Outline symbols only, so no row reads heavier than its neighbors, and
        /// one gear (General): Advanced uses sliders so the two never look alike.
        var systemIcon: String {
            switch self {
            case .general: return "gear"
            case .songRequests: return "music.note.list"
            case .websocket: return "tv.badge.wifi"
            case .streamDeck: return "square.grid.3x3"
            case .historyStats: return "chart.bar.xaxis"
            case .twitchIntegration: return "message.badge.waveform"
            case .discord: return "headphones"
            case .softwareUpdate: return "arrow.down.circle"
            case .advanced: return "slider.horizontal.3"
            case .about: return "info.circle"
            #if DEBUG
            case .debug: return "ladybug"
            #endif
            }
        }

        /// Asset catalog name for brand icons, `nil` for sections using SF Symbols.
        var brandIcon: String? {
            switch self {
            case .twitchIntegration: return "TwitchLogo"
            case .discord: return "DiscordLogo"
            default: return nil
            }
        }
    }

    // MARK: - State

    /// The app-wide Twitch view model (a singleton), held in `@State` so this
    /// view observes it.
    @State private var twitchViewModel = TwitchViewModel.shared
    /// Stable identity for this Settings presentation, including view recreation.
    @State private var twitchOAuthOwner =
        TwitchViewModel.OAuthPresentationOwner.settings(UUID())

    /// The running `AppDelegate`, or `nil` in previews. Source of the live
    /// Twitch, WebSocket, and song-request services.
    private var appDelegate: AppDelegate? {
        AppDelegate.shared
    }

    /// Drives the reset confirmation alert. Bound into `AdvancedSettingsView`,
    /// whose reset button sets it.
    @State private var showingResetAlert = false

    /// Type-to-confirm text for the reset alert. The destructive "Reset" button
    /// stays disabled until this matches `resetConfirmWord` exactly, so wiping
    /// everything takes a deliberate keystroke, not a stray click. Cleared on
    /// both alert exits.
    @State private var resetConfirmText = ""

    /// Set when a factory reset aborts, so the user learns nothing was erased.
    @State private var resetError: UserFacingError?

    /// The exact (case-sensitive) word the user must type to enable Reset.
    private let resetConfirmWord = "RESET"

    /// The pane on screen. Also set by deep links and cross-pane jumps
    /// (for example "Configure" rows and `reconnectTwitch`).
    @State private var selectedSection: SettingsSection = .general

    #if DEBUG
    /// The Debug pane's tool. Lives here because the sidebar picks it (as
    /// sub-rows under Debug) and the pane renders it.
    @State private var debugTool: DebugSection = .inspectors
    #endif

    /// In-flight deep-link scroll + flash. Replaced (and cancelled) by each
    /// new link so a slow first link can never land on top of a second one.
    @State private var deepLinkTask: Task<Void, Never>?

    /// Sidebar column visibility. Bound into `NavigationSplitView` so the
    /// automatic title-bar toggle (and any future programmatic show/hide) drives
    /// a single source of truth.
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    // MARK: - Body

    /// The sidebar. Debug builds also hand it the Debug tool binding.
    private var sidebar: SettingsSidebarView {
        #if DEBUG
        SettingsSidebarView(selection: $selectedSection, debugTool: $debugTool, groups: Self.sidebarGroups)
        #else
        SettingsSidebarView(selection: $selectedSection, groups: Self.sidebarGroups)
        #endif
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                // Fixed width (System Settings style). A ranged width is a trap
                // here: NSSplitView autosaves the column frames under the scene
                // id and restores them WITHOUT clamping to `min:`, so a stale
                // narrow width (e.g. captured mid-collapse animation) comes back
                // and truncates every section label.
                // The autosave is switched off and the divider re-pinned in
                // `SettingsWindowConfigurator`, which reaches the real `NSSplitView`
                // through the window. Doing it from a `.background()` view here does
                // not work: that view's superview chain never reaches the split view.
                .navigationSplitViewColumnWidth(AppConstants.SettingsUI.sidebarWidth)
                // Remove SwiftUI's automatic sidebar toggle here, on the sidebar
                // column it belongs to. Removing it from the outer split chain
                // left it in place (two toggles); our detail-toolbar toggle is
                // the only one we want.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            // One reader for every pane: `ScrollViewProxy.scrollTo` reaches into
            // whichever nested ScrollView contains the `DeepLinkAnchor` id, so
            // panes that own their own scroll layout need no extra plumbing.
            ScrollViewReader { proxy in
                detailPane
                    .onAppear { applyPendingNavigation(proxy) }
                    .onChange(of: SettingsNavigation.shared.pending) { _, _ in
                        applyPendingNavigation(proxy)
                    }
            }
            // Names the pane that is actually on screen, which is the only
            // signal a UI test has that a sidebar click finished. The row click
            // is asynchronous, so without this a test can only assert the row it
            // clicked exists, and a screenshot taken right after would sometimes
            // catch the previous pane. `.contain` is what makes the identifier
            // resolve to a real accessibility element; an identifier on a bare
            // container does not.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings.pane.\(selectedSection.rawValue)")
            .scrollEdgeEffectStyle(.hard, for: .top)
            .transaction(value: selectedSection) { $0.disablesAnimations = true }
            .onChange(of: selectedSection) { _, newSection in
                // Cancel in-progress Twitch OAuth if user navigates away
                if newSection != .twitchIntegration, twitchViewModel.authState.isInProgress {
                    twitchViewModel.requestOAuthCancellation(ifOwnedBy: twitchOAuthOwner)
                }
            }
            .padding(.top, DSSpace.s2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .navigationTitle(selectedSection.rawValue)
            // The sidebar toggle lives on the DETAIL toolbar, not the sidebar's.
            // SwiftUI's automatic toggle sits in the leading (sidebar) toolbar
            // segment; while the column animates to zero width that segment can't
            // fit the toggle for a frame or two, so AppKit paints the segment's
            // overflow `>>` chevron at the divider. Hosting our own toggle in the
            // detail segment (right of the sidebar tracking separator) leaves the
            // collapsing sidebar segment with no item to overflow, and matches
            // the native reference, which shows the toggle at the detail's leading
            // edge.
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button(action: toggleSidebar) {
                        Image(systemName: "sidebar.leading")
                    }
                    .help("Toggle Sidebar")
                    .accessibilityLabel("Toggle Sidebar")
                    .accessibilityIdentifier("sidebarToggleButton")
                }
            }
        }
        .onAppear {
            // Link the view model to the app delegate's service (without reconnecting)
            twitchViewModel.twitchService = appDelegate?.twitchService

            // Initialize the view model's connection state from the service so the UI
            // reflects whether we are already joined (prevents missed callbacks).
            twitchViewModel.channelConnected = appDelegate?.twitchService?.currentlyConnected ?? false
        }
        .onDisappear {
            twitchViewModel.requestOAuthCancellation(ifOwnedBy: twitchOAuthOwner)
        }
        // `SettingsWindowConfigurator` keeps the native title visible and the title
        // bar transparent. The automatic
        // sidebar toggle is removed on the sidebar column itself (above); our
        // detail-toolbar toggle replaces it. `columnVisibility` is threaded in so
        // every sidebar toggle re-asserts the chrome (the toggle re-themes the
        // title bar back to the default visible-title / opaque look otherwise).
        .background(SettingsWindowConfigurator(columnVisibility: columnVisibility))
        .frame(
            minWidth: AppConstants.SettingsUI.minWidth,
            idealWidth: AppConstants.SettingsUI.idealWidth,
            minHeight: AppConstants.SettingsUI.minHeight,
            idealHeight: AppConstants.SettingsUI.idealHeight
        )
        .alert("Erase everything?", isPresented: $showingResetAlert) {
            TextField("Type \(resetConfirmWord) to confirm", text: $resetConfirmText)
                .accessibilityLabel("Type \(resetConfirmWord) to confirm reset")
                .accessibilityIdentifier("resetSettingsConfirmField")

            Button("Cancel", role: .cancel) { resetConfirmText = "" }
            .accessibilityLabel("Cancel reset")
            .accessibilityHint("Cancels the reset and keeps current settings")
            .accessibilityIdentifier("resetSettingsCancelButton")

            Button("Erase & Reset", role: .destructive) {
                resetSettings()
                resetConfirmText = ""
            }
            .disabled(resetConfirmText != resetConfirmWord)
            .accessibilityLabel("Confirm erase and reset")
            .accessibilityHint("Permanently erases all data and relaunches WolfWave")
            .accessibilityIdentifier("resetSettingsConfirmButton")
        } message: {
            Text("This wipes everything: settings, Twitch and Discord sign-in, logs, listening history, and the artwork cache. Waiting channel-point requests will be refunded. WolfWave restarts as a fresh install. This can't be undone.\n\nType \(resetConfirmWord) to confirm.")
        }
        // A reset that stops partway has to say so. It used to write to a
        // property no view rendered and then return, so the user was told
        // nothing and could reasonably believe their data was erased.
        .alert("Reset Stopped Partway", isPresented: .constant(resetError != nil)) {
            if resetError?.id == Self.resetIncompleteErrorID {
                // Sign-ins and settings are already gone at this point, so
                // dismissing would leave a half-reset process running. The only
                // way out is the relaunch; the next launch starts clean.
                Button("Relaunch") {
                    resetError = nil
                    relaunchApp()
                }
                .accessibilityIdentifier("resetSettingsErrorRelaunch")
            } else {
                Button("OK") { resetError = nil }
                    .accessibilityIdentifier("resetSettingsErrorDismiss")
            }
        } message: {
            // An alert shows its message as plain text, so reset errors carry
            // no Markdown: `**bold**` would print its asterisks here.
            Text(resetError?.message ?? "")
        }
        // Clear on the source-of-truth lifecycle event so every dismissal path
        // (Cancel, Escape, click-away) starts the next attempt with an empty field.
        .onChange(of: showingResetAlert) { _, isPresented in
            if !isPresented { resetConfirmText = "" }
        }
    }
    
    // MARK: - Detail Views

    /// Detail content for the selected section. Most sections render inside a
    /// shared scrolling, width-clamped column. A few opt out because they own
    /// their own scroll layout: General, Song Requests, and History & Stats
    /// (each a plain ScrollView), plus the DEBUG-only Debug tab (jump-nav rail).
    @ViewBuilder
    private var detailPane: some View {
        if selectedSection == .general {
            generalDetail
        } else if selectedSection == .songRequests {
            SongRequestSettingsView(
                openTwitchSettings: { selectedSection = .twitchIntegration },
                reconnectTwitch: reconnectTwitch
            )
        } else if selectedSection == .historyStats {
            HistoryStatsSettingsView(
                openTwitchSettings: { selectedSection = .twitchIntegration },
                reconnectTwitch: reconnectTwitch
            )
        } else {
            #if DEBUG
            if selectedSection == .debug {
                DebugSettingsView(selected: $debugTool)
            } else {
                standardDetailScroll
            }
            #else
            standardDetailScroll
            #endif
        }
    }

    /// General pane. Owns its own plain-ScrollView layout (see `GeneralSettingsView`),
    /// so it bypasses `standardDetailScroll`. `configure` routes the integration
    /// "Configure" rows to the matching sidebar section.
    private var generalDetail: some View {
        GeneralSettingsView(configure: { target in
            switch target {
            case .twitch: selectedSection = .twitchIntegration
            case .discord: selectedSection = .discord
            case .obs: selectedSection = .websocket
            }
        })
    }

    /// Shared scrolling column for panes that don't own their layout. The same
    /// ``SettingsPaneScroll`` General and Song Requests use, so every pane's
    /// column lands at the same x whether or not it scrolls.
    private var standardDetailScroll: some View {
        SettingsPaneScroll {
            detailView(for: selectedSection)
        }
    }

    /// Pane body rendered inside `standardDetailScroll`. Cases that `detailPane`
    /// routes elsewhere return `EmptyView` only to keep the switch exhaustive.
    @ViewBuilder
    private func detailView(for section: SettingsSection) -> some View {
        switch section {
        case .general:
            // General owns its own plain-ScrollView layout and is routed via
            // `generalDetail` in `detailPane`, bypassing this shared scroll
            // wrapper. Kept here only to satisfy switch exhaustiveness.
            EmptyView()
        case .songRequests:
            // Song Requests owns its own plain-ScrollView layout and is routed
            // via `detailPane`, bypassing this shared scroll wrapper. Kept here
            // only to satisfy switch exhaustiveness.
            EmptyView()
        case .websocket:
            WebSocketSettingsView()
        case .streamDeck:
            StreamDeckSettingsView(openStreamWidgets: { selectedSection = .websocket })
        case .historyStats:
            // History & Stats owns a full-width scroll layout and is routed via
            // `detailPane`, bypassing this shared scroll wrapper. Kept here only
            // to satisfy switch exhaustiveness.
            EmptyView()
        case .twitchIntegration:
            twitchIntegrationView()
        case .discord:
            DiscordSettingsView()
        case .softwareUpdate:
            SoftwareUpdateSettingsView()
        case .advanced:
            AdvancedSettingsView(showingResetAlert: $showingResetAlert)
        case .about:
            AboutSettingsView()
        #if DEBUG
        case .debug:
            // Unreachable: `detailPane` intercepts `.debug` so the pane can own
            // its own scroll for SettingsNavRail. Present only for switch
            // exhaustiveness, matching .general / .songRequests / .historyStats.
            EmptyView()
        #endif
        }
    }

    // MARK: - Deep Links

    /// Consumes `SettingsNavigation.shared.pending`: selects the pane, then on
    /// the next run-loop turn (after the pane has mounted its anchors) scrolls
    /// to the section and triggers its highlight flash.
    private func applyPendingNavigation(_ proxy: ScrollViewProxy) {
        guard let link = SettingsNavigation.shared.pending else { return }
        SettingsNavigation.shared.pending = nil
        deepLinkTask?.cancel()
        SettingsNavigation.shared.highlighted = nil
        selectedSection = link.pane
        guard let section = link.section else { return }
        deepLinkTask = Task { @MainActor in
            // ponytail: a short delay lets the pane mount; use a layout signal
            // if a heavy pane ever misses the scroll.
            guard (try? await Task.sleep(for: .milliseconds(120))) != nil else { return }
            withAnimation(.easeInOut(duration: DSMotion.Duration.slow)) {
                proxy.scrollTo(DeepLinkAnchor(slug: section), anchor: .top)
            }
            SettingsNavigation.shared.highlighted = section
            // Expiry lives here, not in the anchor: a slug with no mounted
            // anchor (feature off, stale docs link) must still clear.
            guard (try? await Task.sleep(for: .seconds(DSMotion.Duration.pulseSlow * 2))) != nil else { return }
            if SettingsNavigation.shared.highlighted == section {
                SettingsNavigation.shared.highlighted = nil
            }
        }
    }

    // MARK: - Sidebar Helpers

    /// Grouped sidebar layout. Headers keep related sections together so the
    /// list scans cleanly, each group covering one concept: General first, then
    /// linked services (Integrations), on-stream features, insights, and the
    /// app-level pages. Within App, order runs most- to least-reached (update →
    /// advanced → info), so the read-only About anchors the bottom. `.debug` is
    /// appended to the App group in DEBUG builds.
    private static var sidebarGroups: [(title: String?, sections: [SettingsSection])] {
        var app: [SettingsSection] = [.softwareUpdate, .advanced, .about]
        #if DEBUG
        app.append(.debug)
        #endif
        return [
            (nil, [.general]),
            ("Integrations", [.twitchIntegration, .discord]),
            ("On Stream", [.websocket, .streamDeck, .songRequests]),
            ("Insights", [.historyStats]),
            ("App", app)
        ]
    }

    /// Twitch detail pane: auth settings plus the bot commands card.
    private func twitchIntegrationView() -> some View {
        VStack(alignment: .leading, spacing: AppConstants.SettingsUI.sectionSpacing) {
            TwitchSettingsView(
                viewModel: twitchViewModel,
                oauthOwner: twitchOAuthOwner
            )

            Divider()
                .padding(.vertical, DSSpace.s1)

            TwitchCommandsCard(viewModel: twitchViewModel, onReconnect: reconnectTwitch)
                .deepLinkSection("commands")

            Divider()
                .padding(.vertical, DSSpace.s1)

            CustomCommandsCard(viewModel: twitchViewModel, onReconnect: reconnectTwitch)
                .deepLinkSection("custom-commands")
        }
    }

    /// The "Reconnect with Twitch" action behind every expired-sign-in
    /// ``TwitchConnectionNotice`` outside the Twitch auth card.
    ///
    /// Jumps to the Twitch pane's account card first, because that is where the
    /// device code renders: starting OAuth from Song Requests or History & Stats
    /// alone would leave the code off screen. Navigating *to* the Twitch pane
    /// never trips the leave-pane OAuth cancel in `onChange(of: selectedSection)`.
    private func reconnectTwitch() {
        SettingsNavigation.shared.pending = SettingsDeepLink(pane: .twitchIntegration, section: "account")
        twitchViewModel.startOAuth(owner: twitchOAuthOwner)
    }

    // MARK: - Helpers

    /// Toggles the sidebar column between visible (`.all`) and hidden
    /// (`.detailOnly`). Drives the detail-toolbar toggle button that
    /// replaces SwiftUI's automatic sidebar-segment toggle (see `body`).
    private func toggleSidebar() {
        columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
    }

    /// Wipes every trace of the app's state and relaunches into a fresh
    /// install. This is a true factory reset, not just a preferences reset.
    ///
    /// Order matters: stop outward connections, then tear down their config.
    /// 1. Disconnect Twitch and clear its in-memory state
    /// 2. Disconnect Discord Rich Presence and await the WebSocket server stop
    /// 3. Delete every Keychain credential (Twitch tokens + WebSocket tokens)
    /// 4. Drain and clear live custom-command and song-blocklist owners
    /// 5. Remove every UserDefaults key the app writes
    /// 6. Delete the on-disk container (logs, listening history, artwork
    ///    cache, crash markers, diagnostics)
    /// 7. Relaunch into a clean state so onboarding returns and live services
    ///    boot without stale in-memory state
    private func resetSettings() {
        Task { @MainActor in await performResetSettings() }
    }

    /// First gate of the factory reset: runs the Twitch teardown and turns a
    /// failure into the "nothing was erased" alert. Static and closure-driven so
    /// tests can exercise it without a live view model.
    ///
    /// - Parameter clearCredentials: Disconnects Twitch and clears its stored
    ///   grant; returns `false` when that could not be done safely.
    /// - Returns: `nil` when the reset may continue, otherwise the error to show.
    static func twitchResetError(clearCredentials: () async -> Bool) async -> UserFacingError? {
        guard await clearCredentials() else {
            return UserFacingError(
                id: "settings.resetAborted.twitch",
                title: "Reset stopped",
                cause: "Twitch couldn't disconnect safely, so nothing was erased.",
                fix: "Try again. If it keeps failing, restart WolfWave and retry.",
                severity: .error,
                actions: [.retry, .reportBug]
            )
        }
        return nil
    }

    /// Error id for a reset whose credentials and settings were cleared but
    /// whose on-disk container could not be removed.
    static let resetIncompleteErrorID = "settings.resetIncomplete"

    /// Removes the on-disk container, retrying once because the logger can
    /// recreate a file mid-removal. Returns `nil` when the container is gone,
    /// or the alert error (id `resetIncompleteErrorID`) when it is not.
    ///
    /// By the time this runs, sign-ins and preferences are already erased, so
    /// the copy must not claim that nothing was.
    static func containerWipeError(wipe: () -> Bool) -> UserFacingError? {
        if wipe() || wipe() { return nil }
        return UserFacingError(
            id: resetIncompleteErrorID,
            title: "Reset stopped partway",
            cause: "Your settings and sign-ins were cleared, but your history and logs "
                + "couldn't be erased.",
            fix: "Relaunch to finish. If it keeps happening, restart your Mac.",
            severity: .error,
            actions: [.reportBug]
        )
    }

    /// The alert error for a Keychain sweep that macOS refused. The reset
    /// stops here, before any preference or file is removed.
    static func keychainResetError() -> UserFacingError {
        UserFacingError(
            id: "settings.resetAborted",
            title: "Reset stopped partway",
            cause: "Your saved Twitch and Discord sign-ins couldn't be removed, "
                + "so nothing was erased.",
            fix: "Try again. If it keeps failing, restart your Mac and retry.",
            severity: .error,
            actions: [.retry, .reportBug]
        )
    }

    /// Performs factory-reset teardown in order; notably, Twitch must finish
    /// leaving before a later account or relaunch can reuse the service.
    private func performResetSettings() async {
        // Twitch must be proven safe first; an aborted reset should not partially
        // disable unrelated outward integrations.
        // Twitch: disconnect + clear in-memory view-model state.
        // clearCredentials() leaves the channel first when connected.
        if let error = await Self.twitchResetError(clearCredentials: {
            await twitchViewModel.clearCredentials(
                refundWaitingRequests: true,
                discardOpaqueRedemptionRecovery: true)
        }) {
            resetError = error
            Log.warn(
                "SettingsView: Factory reset aborted because Twitch teardown was not safe",
                category: .app)
            return
        }

        // Disconnect remaining outward integrations before clearing their config.
        NotificationCenter.default.postEnabled(.discordPresenceChanged, enabled: false)
        NotificationCenter.default.postWebSocketServerChanged(enabled: false)
        // Await the control socket itself as well as broadcasting the setting.
        // This prevents new Stream Deck blocklist mutations from starting while
        // the reset drains the live SongBlocklist actor below.
        await appDelegate?.websocketServer?.setEnabled(false)

        // Keychain: wipe every stored credential in one sweep. Abort before
        // preferences or files are removed if macOS refuses the deletion.
        do {
            try KeychainService.deleteAll()
        } catch {
            resetError = Self.keychainResetError()
            Log.error(
                "SettingsView: Factory reset Keychain deletion failed - \(error.localizedDescription)",
                category: .app)
            return
        }

        // Detach the live song-request owner before the actor barrier. Earlier
        // mutations drain first; later tasks either see no service or are rejected
        // by the actor reset gate, so they cannot rewrite the removed preference.
        // Clear the MainActor-owned command store after the await so no UI
        // mutation can run between its clear and the synchronous defaults sweep.
        let liveSongRequestService = appDelegate?.songRequestService
        appDelegate?.songRequestService = nil
        liveSongRequestService?.stopPlaybackMonitoring()
        await liveSongRequestService?.blocklist.prepareForFactoryReset()
        CustomCommandStore.shared.clearAll()

        // UserDefaults: remove every key the app writes.
        AppConstants.UserDefaults.allKeys.forEach {
            DefaultsStore.store.removeObject(forKey: $0)
        }

        // On-disk data: logs, listening history, artwork cache, crash
        // markers, diagnostics: the whole Application Support container.
        if let error = Self.containerWipeError(wipe: { AppContainer.wipe() }) {
            // Do not return into a half-reset process: the alert's only button
            // relaunches the app.
            resetError = error
            Log.error(
                "SettingsView: Factory reset could not remove the on-disk container",
                category: .reset)
            return
        }

        // Relaunch into a clean, fresh-install state.
        relaunchApp()
    }

    /// Relaunches WolfWave in a new process, then quits the current instance.
    ///
    /// Uses `NSWorkspace.openApplication`, which is sandbox-safe. Spawning
    /// `/usr/bin/open` or a raw `Process` is blocked under the App Sandbox.
    /// `createsNewApplicationInstance` lets the new copy start while this one
    /// is still terminating.
    ///
    /// Terminates only when the new instance actually launched. If the launch
    /// fails we keep this process alive rather than leaving the user with no
    /// running app after a wipe.
    private func relaunchApp() {
        let bundleURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { app, error in
            DispatchQueue.main.async {
                if let error {
                    Log.error(
                        "Relaunch after reset failed: \(error.localizedDescription)",
                        category: .reset
                    )
                    return
                }
                guard app != nil else {
                    Log.error("Relaunch after reset returned no app instance", category: .reset)
                    return
                }
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

// MARK: - Window Configurator

/// Reaches the SwiftUI `Settings` window via `view.window` and applies the
/// native title and transparent title bar. The detail's `navigationTitle` names
/// the selected pane consistently, including after the sidebar is toggled.
///
/// Chrome and the initial sidebar width are configured; `styleMask` is left to SwiftUI,
/// so SwiftUI retains ownership of the window's native behavior.
struct SettingsWindowConfigurator: NSViewRepresentable {
    /// A user explicitly opened Settings, so it belongs above other apps' windows.
    ///
    /// Raising it once is not enough in menu-only mode: macOS hands focus back to
    /// the previous app as the status menu closes, and that can land after the
    /// raise and leave Settings behind. Raise it again while that settles.
    static func bringToFront(_ window: NSWindow) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        raise(window)
        Task {
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(200))
                // Not visible means still opening, closed, or minimized: leave it alone.
                if window.isVisible, !NSApp.isActive { raise(window) }
            }
        }
    }

    private static func raise(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    /// Includes ordered-out and minimized Settings without matching another window.
    static func settingsWindow(in windows: [NSWindow] = NSApp.windows) -> NSWindow? {
        windows.first { $0.identifier?.rawValue == WolfWaveApp.settingsWindowID }
    }

    /// Bound to the split view's column visibility so `updateNSView` fires on
    /// every sidebar toggle and the initial width repair leaves a hidden column alone.
    let columnVisibility: NavigationSplitViewVisibility

    /// One coordinator per hosted view; it remembers which window had its
    /// sidebar width repaired.
    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Returns a zero-size placeholder wired to the coordinator. The host
    /// window usually isn't attached yet during `makeNSView`, so the first
    /// chrome pass runs once ``WindowAttachmentView`` reports a window.
    func makeNSView(context: Context) -> WindowAttachmentView {
        let view = WindowAttachmentView(frame: .zero)
        updateNSView(view, context: context)
        return view
    }

    /// Refreshes the configure closure with the current column visibility and
    /// re-applies the chrome on every update, including each sidebar toggle.
    func updateNSView(_ view: WindowAttachmentView, context: Context) {
        let coordinator = context.coordinator
        view.configureWindow = { window in
            coordinator.configure(window, visibility: columnVisibility)
        }
        view.scheduleConfiguration()
    }

    /// Zero-size placeholder that applies the Settings window chrome whenever
    /// it joins a window (`viewDidMoveToWindow`) or SwiftUI updates it.
    ///
    /// Configuration is always deferred one runloop tick. Toggling the sidebar
    /// re-themes the title bar (restoring the default title and opaque bar) on
    /// the same runloop pass, so a synchronous re-assert loses that race. Do not
    /// drop the async hop.
    final class WindowAttachmentView: NSView {
        /// Applies the chrome to the host window. Replaced on every
        /// `updateNSView` so it captures the latest column visibility.
        var configureWindow: ((NSWindow) -> Void)?

        /// Covers a window that attaches after `makeNSView` returned.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleConfiguration()
        }

        /// Runs ``configureWindow`` on the next runloop tick, once the view has
        /// a window. A no-op while detached.
        func scheduleConfiguration() {
            // Let the host finish attaching and SwiftUI finish updating (or
            // re-theming) the title bar before applying our app chrome.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                self.configureWindow?(window)
            }
        }
    }

    /// Holds the one-shot sidebar-width repair state across updates.
    @MainActor
    final class Coordinator {
        /// The window whose sidebar width was already repaired. Weak so a closed
        /// window doesn't linger; a new window gets its own repair.
        private weak var repairedWindow: NSWindow?

        /// Shows the native title and makes the title bar transparent (every call,
        /// cheap when already set). Until the repair has landed for this
        /// window it also turns off the split view's frame autosave and pins
        /// the divider to `SettingsUI.sidebarWidth`.
        ///
        /// The width repair is skipped while the sidebar is hidden or collapsed
        /// (frame width of one point or less) so it never reopens a column the
        /// user closed; it retries on the next update instead.
        func configure(_ window: NSWindow?, visibility: NavigationSplitViewVisibility) {
            guard let window else { return }
            window.identifier = NSUserInterfaceItemIdentifier(WolfWaveApp.settingsWindowID)
            if SettingsNavigation.shared.consumeOpenRequest() {
                SettingsWindowConfigurator.bringToFront(window)
            }
            if window.titleVisibility != .visible { window.titleVisibility = .visible }
            if !window.titlebarAppearsTransparent { window.titlebarAppearsTransparent = true }

            guard repairedWindow !== window,
                  let contentView = window.contentView,
                  let split = SettingsWindowConfigurator.firstSplitView(in: contentView),
                  let sidebar = split.arrangedSubviews.first else { return }

            split.autosaveName = nil
            guard visibility != .detailOnly, sidebar.frame.width > 1 else { return }
            // Repair a restored narrow width once; later updates must not fight the toggle.
            repairedWindow = window
            let target = AppConstants.SettingsUI.sidebarWidth
            if abs(sidebar.frame.width - target) > 0.5 {
                split.setPosition(target, ofDividerAt: 0)
            }
        }
    }

    /// Depth-first search for the first `NSSplitView` under `view`.
    ///
    /// Searches downward from the window's content view rather than upward from a
    /// hosted SwiftUI background view, whose superview chain does not reach the
    /// split view.
    @MainActor
    private static func firstSplitView(in view: NSView) -> NSSplitView? {
        if let split = view as? NSSplitView { return split }
        for subview in view.subviews {
            if let found = firstSplitView(in: subview) { return found }
        }
        return nil
    }
}

// MARK: - Preview

#Preview {
    SettingsView()
        .frame(
            width: AppConstants.SettingsUI.idealWidth,
            height: AppConstants.SettingsUI.idealHeight
        )
}
