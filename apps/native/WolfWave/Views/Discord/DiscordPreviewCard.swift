//
//  DiscordPreviewCard.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-16.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// Mock Discord profile activity card rendered inside Settings.
///
/// Driven entirely by inputs so the live settings UI can preview button label
/// edits, toggle changes, and state-line tweaks without waiting for the
/// Discord client to update.
///
/// The card mirrors what Discord *actually* shows. A track is only rendered in
/// the `.playing` and `.paused` modes; when nothing is playing, Apple Music is
/// closed, or Discord itself isn't running, the card renders a matching empty
/// state instead of a stale song. This keeps the preview honest about the fact
/// that the real presence is cleared (shows nothing on the profile) outside of
/// active playback.
///
/// Visual styling deliberately matches the Discord desktop client (dark grey
/// surface, muted "Listening to WolfWave" header with a green now-playing dot,
/// gray pill buttons) rather than macOS Liquid Glass. This view represents
/// Discord, not native chrome, so `.glassEffect()` should NOT be applied here.
struct DiscordPreviewCard: View {

    @State private var artworkLoader = ArtworkImageLoader()
    @Environment(\.accessibilityReduceMotion) private var reduceArtworkMotion

    // MARK: - Types

    /// What the card is currently representing. Drives the header, dot color,
    /// body content, and whether buttons render.
    enum Mode: Equatable {
        /// A track is actively playing. Full card, moving progress, buttons.
        case playing
        /// A track is loaded but paused. Track stays, no bar, "Paused" badge.
        case paused
        /// Apple Music is open but nothing is playing. Real presence is cleared.
        case stopped
        /// Apple Music isn't running. Real presence is cleared.
        case musicClosed
        /// Discord client isn't running, so nothing can be shown on the profile.
        case discordOffline
        /// Discord may be running, but WolfWave isn't connected to it yet:
        /// still connecting (`failed == false`), or the last attempt failed in
        /// a way the pane's error message explains (`failed == true`). Same
        /// empty layout and height as `.discordOffline`, different copy, so
        /// the card never tells the user to open an app that's already open.
        case discordUnavailable(failed: Bool)
        /// Opt-in idle activity: nothing playing, but WolfWave stays on the
        /// profile as "Listening to WolfWave" · idle instead of clearing.
        case idleActivity

        /// Whether this mode renders the track + buttons (vs. an empty state).
        var showsTrack: Bool { self == .playing || self == .paused }

        var showsProgress: Bool { self == .playing }

        /// Whether the header reads "LISTENING TO WOLFWAVE" (an activity is on
        /// the profile) vs. just "WOLFWAVE" (no activity).
        var showsListeningHeader: Bool {
            self == .playing || self == .paused || self == .idleActivity
        }
    }

    /// How much room the card takes. `.regular` is the Settings card;
    /// `.compact` is the onboarding example (116pt instead of 150 with no buttons).
    enum Density {
        /// The Settings Discord pane's card.
        case regular
        /// Smaller art, padding, and gaps, for the onboarding example.
        case compact

        /// Edge of the large art tile.
        var artworkSize: CGFloat {
            switch self {
            case .regular: 80
            case .compact: 64
            }
        }

        /// Inner padding of the card.
        var padding: CGFloat {
            switch self {
            case .regular: DSSpace.s5
            case .compact: DSSpace.s4
            }
        }

        /// Gap between the header, the content, and the buttons.
        var sectionSpacing: CGFloat {
            switch self {
            case .regular: DSSpace.s4
            case .compact: DSSpace.s3
            }
        }
    }

    /// A single button row in the mock card.
    struct PreviewButton: Equatable {
        /// Pill text, as the user typed it.
        let label: String
        /// Destination. Carried for parity with the real payload; the mock
        /// pill isn't clickable, so it is never opened.
        let url: String
    }

    // MARK: - Properties

    /// Which state the card mirrors. Track fields are ignored unless
    /// `mode.showsTrack`.
    var mode: Mode = .playing
    /// Size of the card. Defaults to the Settings look.
    var density: Density = .regular
    /// The `details` line (song title).
    let trackTitle: String
    /// Artist line under the title.
    let artist: String
    /// Album line (the real presence puts it in `large_text`).
    let album: String
    /// Album art; `nil` falls back to the Apple Music tile, like the real
    /// payload's `large_image`.
    let artworkURL: URL?
    /// First / second presence buttons; `nil` hides that pill.
    let button1: PreviewButton?
    let button2: PreviewButton?

    /// Hover tooltip for the small Apple Music badge. When non-nil, mirrors the
    /// playlist text Discord shows on the small icon (`assets.small_text`).
    var playlistTooltip: String?

    // MARK: - Constants

    /// Discord card background `#2B2D31`.
    private let cardBackground = AppConstants.Brand.discordSurface
    /// Discord button background `#4E5058`.
    private let buttonBackground = AppConstants.Brand.discordControl
    /// Faux progress bar fill, visual placeholder only.
    private let progressFraction: Double = 0.32

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: density.sectionSpacing) {
            header
            if mode.showsTrack {
                trackContent
                buttons
            } else if mode == .idleActivity {
                idleActivityContent
            } else {
                emptyContent
            }
        }
        .padding(density.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: DSRadius.lg2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DSRadius.lg2, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
        .motionSafe(.easeInOut(duration: DSMotion.Duration.base), value: mode)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    // MARK: - Header

    /// Status dot plus "LISTENING TO WOLFWAVE" (or just "WOLFWAVE" when no
    /// activity is on the profile).
    private var header: some View {
        // Mirrors Discord's real "Listening to <app>" row: muted gray label with
        // the app name brighter, preceded by a status dot. Discord shows the
        // registered application name (WolfWave), not "Apple Music", and the
        // header is never blurple/purple.
        HStack(spacing: DSSpace.s1h) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
            headerLabel
                .foregroundStyle(Color.white.opacity(0.55))
                .font(.system(size: DSFont.Size.sm, weight: .bold))
                .kerning(0.6)
        }
    }

    /// Header dot: success while playing, warning while paused, a faint white
    /// for every state without live playback.
    private var dotColor: Color {
        switch mode {
        case .playing:        return DSColor.success
        case .paused:         return DSColor.warning
        // Not DSColor.neutral: this dot sits on the fixed Discord surface
        // (`partnerDiscordSurface`), not an adaptive one, where the neutral gray
        // is mud-on-mud at 1.9:1. A white wash is the legible off state there.
        case .stopped,
             .musicClosed,
             .discordOffline,
             .discordUnavailable,
             .idleActivity:   return Color.white.opacity(0.35)
        }
    }

    /// Header text with "WOLFWAVE" brightened inside the listening variant.
    private var headerLabel: Text {
        if mode.showsListeningHeader {
            return Text("LISTENING TO \(Text("WOLFWAVE").foregroundStyle(Color.white.opacity(0.9)))")
        }
        return Text("WOLFWAVE").foregroundStyle(Color.white.opacity(0.55))
    }

    // MARK: - Track content

    /// Artwork + title / artist / album + faux progress bar, dimmed when paused.
    private var trackContent: some View {
        HStack(alignment: .top, spacing: DSSpace.s4) {
            artworkView
            VStack(alignment: .leading, spacing: DSSpace.s1) {
                Text(trackTitle)
                    .font(.system(size: DSFont.Size.md, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(artist)
                    .font(.system(size: DSFont.Size.base))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(1)
                Text(album)
                    .font(.system(size: DSFont.Size.body))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
                if mode.showsProgress {
                    progressBar
                        .padding(.top, DSSpace.s1)
                }
            }
        }
        // Paused playback is dimmed and desaturated to read as "on hold".
        .opacity(mode == .paused ? 0.65 : 1)
    }

    /// Large album-art tile (desaturated when paused) with the small source
    /// badge in its bottom-trailing corner.
    private var artworkView: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                if let image = artworkLoader.image {
                    Image(nsImage: image).resizable().scaledToFill()
                        .id(artworkLoader.revision)
                        .transition(.opacity)
                } else {
                    appleMusicTile.transition(.opacity)
                }
            }
            .animation(reduceArtworkMotion ? nil : .easeInOut(duration: DSMotion.Duration.base), value: artworkLoader.revision)
            .transaction { if reduceArtworkMotion { $0.animation = nil } }
            .task(id: artworkURL) { await artworkLoader.load(artworkURL) }
            .frame(width: density.artworkSize, height: density.artworkSize)
            .saturation(mode == .paused ? 0.4 : 1)
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.sm, style: .continuous))

            // Small corner badge mirrors Discord's `assets.small_image`: a play
            // glyph while the song plays, a pause glyph + "Paused" tooltip
            // while paused, exactly as the live presence sends it.
            cornerBadge(
                mode == .paused ? .pause : .play,
                tooltip: mode == .paused ? "Paused" : (playlistTooltip ?? "Apple Music")
            )
        }
    }

    /// Which art the small corner badge shows. Raw values are asset-catalog
    /// names holding the same PNGs uploaded to the Discord portal.
    private enum Badge: String {
        /// A song is playing.
        case play = "DiscordArtPlay"
        /// A song is loaded but paused.
        case pause = "DiscordArtPause"
        /// Idle activity: nothing playing, so the badge names the source.
        case appleMusic = "DiscordArtAppleMusic"
    }

    /// Small badge mirroring Discord's `assets.small_image`. Shared by the
    /// playing, paused, and idle tiles so the badge stays visually identical.
    private func cornerBadge(_ badge: Badge, tooltip: String) -> some View {
        // Renders the real Discord `assets.small_image` art (`play.png` /
        // `pause.png` / `apple_music.png` uploaded to the Discord portal)
        // clipped to a circle, which is exactly how the live client draws the
        // small badge. Previously a hand-built SF Symbol on a gradient stood
        // in for it.
        Image(badge.rawValue)
            .resizable()
            .scaledToFill()
            .frame(width: 22, height: 22)
            .clipShape(Circle())
            .overlay(Circle().stroke(cardBackground, lineWidth: 2))
            .offset(x: 4, y: 4)
            .help(tooltip)
    }

    /// Brand gradient + WolfMark tile used by the empty states (stopped, Music
    /// closed, Discord offline) so the card keeps its shape.
    private var artworkPlaceholder: some View {
        LinearGradient(
            colors: [DSColor.brand500, DSColor.brand800],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(
            Image("WolfMark")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 42, height: 42)
                .foregroundStyle(.white)
        )
    }

    /// Mirrors Discord's `assets.large_image: "apple_music"` art asset: the Apple
    /// Music app icon. The real playing / paused presence falls back to this
    /// large image when no album art URL resolved (`artworkURL ?? "apple_music"`
    /// in `DiscordPresenceBuilder`), so the track tile does the same while the
    /// artwork is missing, loading, or failed.
    private var appleMusicTile: some View {
        // Mirrors Discord's `assets.large_image: "apple_music"` art exactly: the
        // same `apple_music.png` uploaded to the Discord portal, not a rebuilt
        // logo-on-gradient. Rendered on black so the asset's transparent corners
        // read like the live client.
        //
        // The asset's own corner radius is rounder than the tile's `DSRadius.sm`
        // clip, so at 1:1 the black backing peeked through the tile corners. Scale
        // the art up so its rounded corners overshoot the clip and the tile's
        // corner radius defines clean, fully-filled edges.
        Color.black
            .overlay(
                Image("DiscordArtAppleMusic")
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(1.22)
            )
    }

    /// Mirrors Discord's `assets.large_image: "wolfwave"` art exactly: the same
    /// WolfWave app-icon PNG (`discord-assets/wolfwave.png`) that's uploaded to
    /// the Discord developer portal as the `wolfwave` Rich Presence asset. Used
    /// for the idle tile so the preview shows the real registered art instead of
    /// a hand-built `WolfMark`-on-gradient stand-in. Rendered on black so the
    /// asset's transparent edges read like the live client.
    private var wolfWaveArtTile: some View {
        Color.black
            .overlay(
                Image("DiscordArtWolfWave")
                    .resizable()
                    .scaledToFill()
            )
    }

    /// Static progress bar at `progressFraction`. Decorative only; it does not
    /// track the real playback position.
    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.15))
                Capsule()
                    .fill(Color.white.opacity(0.7))
                    .frame(width: geo.size.width * progressFraction)
            }
        }
        .frame(height: 4)
    }

    /// Up to two full-width button pills, in order, skipping `nil`s.
    @ViewBuilder
    private var buttons: some View {
        let visible = [button1, button2].compactMap { $0 }
        if !visible.isEmpty {
            VStack(spacing: DSSpace.s1h) {
                ForEach(visible.indices, id: \.self) { i in
                    buttonPill(label: visible[i].label)
                }
            }
        }
    }

    /// One non-interactive Discord-style button.
    private func buttonPill(label: String) -> some View {
        Text(label)
            .font(.system(size: DSFont.Size.base, weight: .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(buttonBackground)
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.xs, style: .continuous))
    }

    // MARK: - Empty content

    /// Shared empty-state layout for `.stopped`, `.musicClosed`,
    /// `.discordOffline`, and `.discordUnavailable`. The tile alone is
    /// desaturated; the text stays full strength so it reads at 4.5:1 or
    /// better on `partnerDiscordSurface`. Reuses the WolfMark artwork tile so the card keeps its
    /// shape, then explains why nothing is showing on the profile.
    private var emptyContent: some View {
        HStack(alignment: .center, spacing: DSSpace.s4) {
            artworkPlaceholder
                .frame(width: density.artworkSize, height: density.artworkSize)
                .saturation(0.35)
                .opacity(0.7)
                .clipShape(RoundedRectangle(cornerRadius: DSRadius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: DSSpace.s1) {
                Text(emptyHeadline)
                    .font(.system(size: DSFont.Size.md, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .lineLimit(1)
                Text(emptySubtext)
                    .font(.system(size: DSFont.Size.body))
                    // 0.75 white on #2B2D31 is about 8:1; 0.5 sat near 4:1.
                    .foregroundStyle(Color.white.opacity(0.75))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    /// Headline for the empty states; empty for modes that never show it.
    private var emptyHeadline: String {
        switch mode {
        case .stopped:        return "Nothing playing"
        case .musicClosed:    return "Apple Music is closed"
        case .discordOffline: return "Discord isn't running"
        case .discordUnavailable(let failed):
            return failed ? "Not connected to Discord" : "Connecting to Discord"
        case .playing, .paused, .idleActivity: return ""
        }
    }

    /// One-line "what to do" under `emptyHeadline`.
    private var emptySubtext: String {
        switch mode {
        case .stopped:        return "Play a song in Apple Music and it shows up here."
        case .musicClosed:    return "Open Apple Music to share what you're listening to."
        case .discordOffline: return "Open Discord, then your music shows on your profile."
        case .discordUnavailable(let failed):
            return failed
                ? "See the message above for how to fix it."
                : "Your music shows on your profile once it connects."
        case .playing, .paused, .idleActivity: return ""
        }
    }

    // MARK: - Idle activity content

    /// Opt-in idle marker. Looks like a real activity ("Listening to WolfWave ·
    /// Apple Music is idle") so the preview matches what stays on the profile
    /// when the user keeps idle status on. The large tile is the WolfWave logo
    /// with an Apple Music corner badge, mirroring the real payload's
    /// `large_image: wolfwave` + `small_image: apple_music`. No track,
    /// progress, or buttons.
    private var idleActivityContent: some View {
        HStack(alignment: .center, spacing: DSSpace.s4) {
            ZStack(alignment: .bottomTrailing) {
                wolfWaveArtTile
                    .frame(width: density.artworkSize, height: density.artworkSize)
                    .clipShape(RoundedRectangle(cornerRadius: DSRadius.sm, style: .continuous))
                cornerBadge(.appleMusic, tooltip: "Apple Music")
            }
            VStack(alignment: .leading, spacing: DSSpace.s1) {
                Text(AppConstants.Discord.idleDetails)
                    .font(.system(size: DSFont.Size.md, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(AppConstants.Discord.idleState)
                    .font(.system(size: DSFont.Size.base))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Accessibility

    /// One VoiceOver sentence for the whole card (children are combined), so
    /// the mock reads as a single preview rather than loose text.
    private var accessibilitySummary: String {
        switch mode {
        case .playing, .paused:
            var parts = [
                "Discord preview",
                mode == .paused ? "Paused on WolfWave" : "Listening to WolfWave",
                trackTitle, artist, album
            ]
            if let playlistTooltip { parts.append("App icon tooltip: \(playlistTooltip)") }
            if let b1 = button1 { parts.append("Button: \(b1.label)") }
            if let b2 = button2 { parts.append("Button: \(b2.label)") }
            return parts.joined(separator: ", ")
        case .stopped, .musicClosed, .discordOffline, .discordUnavailable:
            return "Discord preview, \(emptyHeadline). \(emptySubtext)"
        case .idleActivity:
            return "Discord preview, Listening to WolfWave, \(AppConstants.Discord.idleDetails), \(AppConstants.Discord.idleState)"
        }
    }
}

// MARK: - Preview

#Preview("Playing") {
    DiscordPreviewCard(
        mode: .playing,
        trackTitle: "Moonlit Howl",
        artist: "Arctic Wolf",
        album: "Tundra Sessions",
        artworkURL: nil,
        button1: .init(label: "Listen on Apple Music", url: "https://music.apple.com/x"),
        button2: .init(label: "Find on Other Services", url: "https://song.link/i/1")
    )
    .padding()
    .frame(width: 360)
    .background(Color.black)
}

#Preview("Paused") {
    DiscordPreviewCard(
        mode: .paused,
        trackTitle: "Lone Runner",
        artist: "Timber Wolf",
        album: "Northern Pines",
        artworkURL: nil,
        button1: .init(label: "Listen on Apple Music", url: "https://music.apple.com/x"),
        button2: nil
    )
    .padding()
    .frame(width: 360)
    .background(Color.black)
}

#Preview("Stopped") {
    DiscordPreviewCard(
        mode: .stopped,
        trackTitle: "",
        artist: "",
        album: "",
        artworkURL: nil,
        button1: nil,
        button2: nil
    )
    .padding()
    .frame(width: 360)
    .background(Color.black)
}

#Preview("Apple Music closed") {
    DiscordPreviewCard(
        mode: .musicClosed,
        trackTitle: "",
        artist: "",
        album: "",
        artworkURL: nil,
        button1: nil,
        button2: nil
    )
    .padding()
    .frame(width: 360)
    .background(Color.black)
}

#Preview("Idle activity") {
    DiscordPreviewCard(
        mode: .idleActivity,
        trackTitle: "",
        artist: "",
        album: "",
        artworkURL: nil,
        button1: nil,
        button2: nil
    )
    .padding()
    .frame(width: 360)
    .background(Color.black)
}

#Preview("Connecting to Discord") {
    DiscordPreviewCard(
        mode: .discordUnavailable(failed: false),
        trackTitle: "",
        artist: "",
        album: "",
        artworkURL: nil,
        button1: nil,
        button2: nil
    )
    .padding()
    .frame(width: 360)
    .background(Color.black)
}

#Preview("Discord offline") {
    DiscordPreviewCard(
        mode: .discordOffline,
        trackTitle: "",
        artist: "",
        album: "",
        artworkURL: nil,
        button1: nil,
        button2: nil
    )
    .padding()
    .frame(width: 360)
    .background(Color.black)
}

#Preview("Compact, light") {
    DiscordPreviewCard(
        mode: .playing,
        density: .compact,
        trackTitle: OnboardingSample.title,
        artist: OnboardingSample.artist,
        album: OnboardingSample.album,
        artworkURL: nil,
        button1: nil,
        button2: nil
    )
    .padding()
    .frame(width: DSDimension.Onboarding.contentMaxWidth)
    .preferredColorScheme(.light)
}

#Preview("Compact, dark") {
    DiscordPreviewCard(
        mode: .playing,
        density: .compact,
        trackTitle: OnboardingSample.title,
        artist: OnboardingSample.artist,
        album: OnboardingSample.album,
        artworkURL: nil,
        button1: nil,
        button2: nil
    )
    .padding()
    .frame(width: DSDimension.Onboarding.contentMaxWidth)
    .preferredColorScheme(.dark)
}
