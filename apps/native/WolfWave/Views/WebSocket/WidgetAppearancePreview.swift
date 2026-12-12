//
//  WidgetAppearancePreview.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-06-04.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI
import WebKit

/// Live, in-app preview of the now-playing overlay widget.
///
/// This is the **real** overlay, not a SwiftUI re-creation of it. It loads the
/// bundled `widget.html` (the exact file OBS renders) in a `WKWebView` running
/// in preview mode, so the preview is pixel-identical to what goes live. Every
/// theme gradient, backdrop blur, noise layer, and glow renders through the same
/// code path. A previous version hand-rolled the card in SwiftUI and drifted out
/// of sync with the web renderer on every theme change; this can't.
///
/// Preview mode (see `setupPreview` in `apps/widget/src/widget.ts`) swaps the
/// WebSocket feed for a direct bridge: we inject an invented demo track once,
/// then push the live appearance *draft* on every edit via `window.WWPreview`.
/// Nothing reaches the real overlay until the user taps Apply. The page paints a
/// checkerboard behind the card so the transparent Default theme reads correctly.
struct WidgetAppearancePreview: View {
    /// The appearance values to render. The settings card passes its live
    /// *draft* here, so the preview tracks every edit instantly even though
    /// those edits don't reach the real overlay until the user taps Apply.
    let config: WidgetAppearanceConfig
    /// Shows the "Live Preview" eyebrow and the Apply reminder above the stage.
    /// Onboarding passes `false`: it has no Apply button, so that copy is wrong there.
    var showsHeader: Bool = true
    /// The invented song the card shows. Settings keeps its own wolf demo song;
    /// onboarding passes the shared `OnboardingSample` song.
    var demoTrack: WidgetPreviewTrack = .settingsDemo
    /// Stage height. `nil` uses the Settings height, sized to the tallest layout.
    var stageHeightOverride: CGFloat?
    /// Whether the web view takes mouse events (clicks, scrolling, the
    /// right-click menu). Onboarding passes `false`: its preview is a picture,
    /// and `.allowsHitTesting(false)` alone may not reach a hosted `NSView`.
    var isInteractive = true

    /// `true` once the page has loaded and received its track and config. The
    /// web view stays transparent until then, so an empty white `WKWebView`
    /// never flashes over a dark window.
    @State private var isReady = false

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s6) {
            if showsHeader {
                header
            }
            stage
        }
    }

    // MARK: - Sizing

    /// The stage height that fits one layout's card with no slack: the layout's
    /// height plus `#root`'s 16px padding on each side (`DSSpace.s10`). An
    /// unknown layout name falls back to Horizontal, so Horizontal gives 132.
    ///
    /// - Parameter layout: A layout name from `AppConstants.Widget.layouts`.
    /// - Returns: The stage height in points.
    static func stageHeight(fitting layout: String) -> CGFloat {
        DSWidgetLayouts.size(layout).height + DSSpace.s10
    }

    // MARK: - Header

    /// "Live Preview" eyebrow plus the Apply reminder.
    private var header: some View {
        VStack(alignment: .leading, spacing: DSSpace.s1h) {
            HStack(spacing: DSSpace.s2) {
                Image(systemName: "eye.fill")
                    .font(.system(size: DSFont.Size.sm, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .controlAccentColor))
                Text("Live Preview").sectionEyebrow()
            }
            Text("Exactly how your overlay looks. Tap Apply to push changes live.")
                .fieldSubtitle()
        }
    }

    // MARK: - Stage

    /// The web view, clipped and outlined. Read by VoiceOver as one element
    /// naming the theme and layout, since the web content isn't meaningful
    /// to it. Until the page is ready, a native stand-in card shows the demo
    /// song on the quiet `.quaternary` fill, so a slow first web-content launch
    /// (or a page that never loads) never leaves an empty box. The real page
    /// then fades in over it (instantly under Reduce Motion).
    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                .fill(.quaternary)
            WidgetPreviewPlaceholder(track: demoTrack)
                .opacity(isReady ? 0 : 1)
                .motionSafe(.easeOut(duration: DSMotion.Duration.base), value: isReady)
            WidgetPreviewWebView(config: config, track: demoTrack, isInteractive: isInteractive) {
                isReady = true
            }
            .opacity(isReady ? 1 : 0)
            .motionSafe(.easeOut(duration: DSMotion.Duration.base), value: isReady)
        }
        .frame(height: stageHeightOverride ?? settingsStageHeight)
        .clipShape(RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DSRadius.lg, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Widget preview, \(config.theme) theme, \(config.layout) layout")
    }

    /// Fixed to the tallest layout (Vertical) so switching layouts never resizes
    /// the stage. A growing/shrinking preview shifts everything below it and
    /// makes the settings pane scroll-jump, so the height stays constant and the
    /// web-rendered card sizes itself within it (the page caps each layout's
    /// width, exactly as OBS does).
    private var settingsStageHeight: CGFloat {
        (DSWidgetLayouts.sizes.values.map(\.height).max() ?? 280) + DSSpace.s11
    }
}

// MARK: - Loading Stand-in

/// A plain native now-playing card shown only while the real `widget.html`
/// loads: artwork, title, artist, and a progress bar for the demo song.
///
/// It is not a re-creation of any theme (the web page stays the source of
/// truth and replaces it as soon as it is ready). It exists so the preview
/// always says what the overlay is for, even on a slow first load.
private struct WidgetPreviewPlaceholder: View {
    /// The demo song the real page will show.
    let track: WidgetPreviewTrack

    var body: some View {
        HStack(spacing: DSSpace.s4) {
            AlbumArtView(size: DSDimension.Onboarding.brandTileSize)
            VStack(alignment: .leading, spacing: DSSpace.s1) {
                Text(track.track)
                    .font(.system(size: DSFont.Size.base, weight: .semibold))
                    .foregroundStyle(.white)
                Text(track.artist)
                    .font(.system(size: DSFont.Size.sm))
                    .foregroundStyle(.white.opacity(0.75))
                progressBar
                    .padding(.top, DSSpace.s1)
            }
            .lineLimit(1)
        }
        .padding(DSSpace.s4)
        .frame(maxWidth: 320, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DSRadius.lg2, style: .continuous)
                .fill(Color.black.opacity(0.78))
        )
    }

    /// Elapsed share of the song, as a thin two-tone bar.
    private var progressBar: some View {
        let fraction = track.duration > 0 ? min(max(track.elapsed / track.duration, 0), 1) : 0
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: proxy.size.width * fraction)
            }
        }
        .frame(height: DSSpace.s1)
    }
}

// MARK: - Web Preview Host

/// Hosts the bundled `widget.html` in a `WKWebView` and drives it through the
/// `window.WWPreview` bridge. The view is created once; appearance edits arrive
/// via `updateNSView` and are pushed to the already-loaded page with a tiny
/// `evaluateJavaScript` call, so changing theme/layout/font is instant.
private struct WidgetPreviewWebView: NSViewRepresentable {
    /// Draft appearance to push into the page.
    let config: WidgetAppearanceConfig
    /// The invented song to seed the card with.
    let track: WidgetPreviewTrack
    /// Whether the web view takes mouse events; see `WidgetAppearancePreview.isInteractive`.
    let isInteractive: Bool
    /// Called once the page has loaded and received the track and config.
    let onReady: () -> Void

    /// One coordinator per web view; tracks load state and the latest draft.
    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Builds the web view in preview mode and loads the bundled `widget.html`
    /// with read access to its folder. A missing bundle file is logged and the
    /// view stays blank.
    func makeNSView(context: Context) -> WidgetPreviewWKWebView {
        let controller = WKUserContentController()
        // Flip the bundle into preview mode *before* its scripts run, so boot
        // takes the preview path (no WebSocket) instead of trying to connect.
        controller.addUserScript(
            WKUserScript(
                source: "window.__WW_PREVIEW__ = true;",
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller

        let webView = WidgetPreviewWKWebView(frame: .zero, configuration: configuration)
        webView.isInteractive = isInteractive
        webView.navigationDelegate = context.coordinator
        // The page paints its own checkerboard stage; keep the web view opaque
        // and let that show through (no private-API transparency needed).
        webView.allowsMagnification = false
        webView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        context.coordinator.pendingConfig = config
        context.coordinator.track = track
        context.coordinator.onReady = onReady

        if let url = Bundle.main.url(forResource: "widget", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            Log.error("WidgetAppearancePreview: widget.html not found in bundle", category: .websocket)
        }
        return webView
    }

    /// Records the new draft and, once the page has loaded, pushes it. Drafts
    /// that arrive before load are applied in `didFinish`.
    func updateNSView(_ webView: WidgetPreviewWKWebView, context: Context) {
        webView.isInteractive = isInteractive
        let coordinator = context.coordinator
        coordinator.pendingConfig = config
        coordinator.onReady = onReady
        let trackChanged = coordinator.track != track
        coordinator.track = track
        guard coordinator.isLoaded else { return }
        if trackChanged {
            coordinator.injectTrack(into: webView)
        }
        coordinator.applyConfig(config, to: webView)
    }

    // MARK: - Coordinator

    /// Navigation delegate that seeds the demo track and replays the latest
    /// draft once the page has finished loading.
    final class Coordinator: NSObject, WKNavigationDelegate {
        /// True after the first `didFinish`; before that, JS calls would run
        /// against a page that hasn't defined `window.WWPreview` yet.
        var isLoaded = false
        /// The most recent draft, applied on load.
        var pendingConfig: WidgetAppearanceConfig?
        /// The invented song to seed the card with, injected on load.
        var track: WidgetPreviewTrack = .settingsDemo
        /// Tells the SwiftUI view the page is ready to be shown.
        var onReady: (() -> Void)?

        /// Page loaded: inject the demo track, apply the pending draft, then
        /// report ready so the stage fades the page in.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            injectTrack(into: webView)
            if let config = pendingConfig {
                applyConfig(config, to: webView)
            }
            onReady?()
        }

        /// Seed the card with the invented demo track (no artwork URL, so the
        /// page draws its WolfWave wolf-mark fallback). Never real artists,
        /// songs, or third-party album art. Serialized with `JSONSerialization`,
        /// so a title with a quote can't break out of the injected JS.
        func injectTrack(into webView: WKWebView) {
            guard let json = track.previewJSON else { return }
            webView.evaluateJavaScript("if (window.WWPreview) { window.WWPreview.track(\(json)); }")
        }

        /// Push the draft appearance to the page. The config is serialized via
        /// `JSONSerialization`, so a font family containing quotes can't break
        /// out of the injected JS string.
        func applyConfig(_ config: WidgetAppearanceConfig, to webView: WKWebView) {
            guard let json = config.previewJSON else { return }
            webView.evaluateJavaScript("if (window.WWPreview) { window.WWPreview.config(\(json)); }")
        }
    }
}

// MARK: - Web View

/// The preview's `WKWebView`, with a switch that hides it from mouse events.
///
/// Returning `nil` from `hitTest(_:)` sends every click, scroll, and
/// right-click past the web view to the SwiftUI view behind it, so a
/// non-interactive preview can never be scrolled, selected, or reloaded from
/// WebKit's context menu.
private final class WidgetPreviewWKWebView: WKWebView {
    /// `false` makes the web view invisible to mouse events.
    var isInteractive = true

    /// The deepest view under `point`, or `nil` while not interactive.
    ///
    /// - Parameter point: The point in the superview's coordinates.
    /// - Returns: The hit view, or `nil` when `isInteractive` is `false`.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isInteractive else { return nil }
        return super.hitTest(point)
    }
}

// MARK: - Preview Track

/// The invented song the overlay preview shows, as one `Equatable` value.
///
/// Settings uses `settingsDemo` (a wolf song); onboarding passes the shared
/// `OnboardingSample` song. Never a real artist, song, or album art.
struct WidgetPreviewTrack: Equatable {
    /// Song title.
    var track: String
    /// Artist name.
    var artist: String
    /// Album title.
    var album: String
    /// Track length in seconds.
    var duration: Double
    /// Playback position in seconds; the preview card holds this one frame.
    var elapsed: Double

    /// The Settings preview's demo song: Midnight Howl by Timber Wolf.
    static let settingsDemo = WidgetPreviewTrack(
        track: "Midnight Howl",
        artist: "Timber Wolf",
        album: "Howls & Echoes",
        duration: 192,
        elapsed: 78
    )

    /// The track as a `now_playing`-shaped JSON object string, ready to splice
    /// into a `window.WWPreview.track(...)` call. Built with `JSONSerialization`
    /// so a quote or backslash in a title is escaped. `nonisolated` so the pure
    /// serialization is usable off the main actor (and from test autoclosures).
    nonisolated var previewJSON: String? {
        let payload: [String: Any] = [
            "track": track,
            "artist": artist,
            "album": album,
            "duration": duration,
            "elapsed": elapsed,
            "isPlaying": true
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }
}

// MARK: - Appearance Config

/// The five user-tunable widget appearance values as one `Equatable` value.
///
/// The settings card edits a *draft* copy of this so changes only reach the live
/// overlay (and `UserDefaults`, which `WebSocketServerService.broadcastWidgetConfig()`
/// reads) when the user taps Apply. The preview renders whatever draft it's handed.
struct WidgetAppearanceConfig: Equatable {
    /// Theme name from `AppConstants.Widget.themes`.
    var theme: String
    /// Layout name from `AppConstants.Widget.layouts`.
    var layout: String
    /// Hex color string; only honored by customizable themes.
    var textColor: String
    /// Hex color string; only honored by customizable themes.
    var backgroundColor: String
    /// CSS font family name passed to the page.
    var fontFamily: String

    /// The shipped defaults from `AppConstants.Widget.Defaults` (Default theme,
    /// Horizontal layout). Onboarding previews this: the user has not styled
    /// anything yet, so it is what the overlay will look like when turned on.
    static let defaults = WidgetAppearanceConfig(
        theme: AppConstants.Widget.Defaults.theme,
        layout: AppConstants.Widget.Defaults.layout,
        textColor: AppConstants.Widget.Defaults.textColor,
        backgroundColor: AppConstants.Widget.Defaults.backgroundColor,
        fontFamily: AppConstants.Widget.Defaults.fontFamily
    )

    /// Snapshot the currently-applied values from `UserDefaults`.
    ///
    /// Theme and layout are checked against the shipped lists on the way in.
    /// This config feeds `@State` drafts that back pickers, so a stored value
    /// naming a theme that no longer exists (renamed, or written by a newer
    /// build) would otherwise reach a `Picker` with no matching tag.
    static func loadApplied(_ defaults: UserDefaults = DefaultsStore.store) -> WidgetAppearanceConfig {
        WidgetAppearanceConfig(
            theme: validated(
                defaults.string(forKey: AppConstants.UserDefaults.widgetTheme),
                in: AppConstants.Widget.themes,
                default: AppConstants.Widget.Defaults.theme),
            layout: validated(
                defaults.string(forKey: AppConstants.UserDefaults.widgetLayout),
                in: AppConstants.Widget.layouts,
                default: AppConstants.Widget.Defaults.layout),
            textColor: defaults.string(forKey: AppConstants.UserDefaults.widgetTextColor) ?? AppConstants.Widget.Defaults.textColor,
            backgroundColor: defaults.string(forKey: AppConstants.UserDefaults.widgetBackgroundColor) ?? AppConstants.Widget.Defaults.backgroundColor,
            fontFamily: defaults.string(forKey: AppConstants.UserDefaults.widgetFontFamily) ?? AppConstants.Widget.Defaults.fontFamily
        )
    }

    /// `stored` when it is one of `allowed`, otherwise `defaultValue`.
    private static func validated(
        _ stored: String?,
        in allowed: [String],
        default defaultValue: String
    ) -> String {
        guard let stored, allowed.contains(stored) else { return defaultValue }
        return stored
    }

    /// Whether the chosen theme exposes editable text/background colors. Preset
    /// themes (Dark, Light, Neon) ship fixed palettes. `nonisolated` so the pure
    /// lookup is usable off the main actor (and from test autoclosures).
    nonisolated var themeCustomizable: Bool {
        DSWidgetThemes.resolve(theme).userCustomizable
    }

    /// The five fields as a `widget_config`-shaped JSON object string, ready to
    /// splice into a `window.WWPreview.config(...)` call. Built with
    /// `JSONSerialization` so user-chosen values (e.g. a font name with a quote)
    /// are escaped and can't break out of the injected JS. `nonisolated` so the
    /// pure serialization is usable off the main actor (and from test autoclosures).
    nonisolated var previewJSON: String? {
        let payload: [String: String] = [
            "theme": theme,
            "layout": layout,
            "textColor": textColor,
            "backgroundColor": backgroundColor,
            "fontFamily": fontFamily
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }
}

// MARK: - Preview

#Preview("Widget Appearance Preview") {
    ScrollView {
        WidgetAppearancePreview(config: .loadApplied())
            .padding()
            .frame(width: 560)
    }
}

#Preview("Onboarding stage, light") {
    WidgetAppearancePreview(
        config: .defaults,
        showsHeader: false,
        demoTrack: OnboardingSample.widgetTrack,
        stageHeightOverride: WidgetAppearancePreview.stageHeight(fitting: AppConstants.Widget.Defaults.layout),
        isInteractive: false
    )
    .padding()
    .frame(width: 440)
    .preferredColorScheme(.light)
}

#Preview("Onboarding stage, dark") {
    WidgetAppearancePreview(
        config: .defaults,
        showsHeader: false,
        demoTrack: OnboardingSample.widgetTrack,
        stageHeightOverride: WidgetAppearancePreview.stageHeight(fitting: AppConstants.Widget.Defaults.layout),
        isInteractive: false
    )
    .padding()
    .frame(width: 440)
    .preferredColorScheme(.dark)
}
