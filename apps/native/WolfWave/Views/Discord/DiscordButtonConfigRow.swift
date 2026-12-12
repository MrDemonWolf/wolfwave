//
//  DiscordButtonConfigRow.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-16.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// Settings row for configuring a single Discord Rich Presence button.
///
/// Lets the user toggle the button on/off and previews the URL that will be sent.
struct DiscordButtonConfigRow: View {

    // MARK: - Properties

    /// Section title shown above the toggle (e.g. "Apple Music link").
    let title: String

    /// URL that the service would send for this button, or nil if unavailable.
    /// Displayed in small monospaced secondary text below the toggle; a
    /// plain-language placeholder when nil or empty.
    let resolvedURL: String?

    /// Accessibility identifier prefix (e.g. "discordButton1"); the toggle and
    /// link get `<prefix>Toggle` / `<prefix>Link`.
    let accessibilityPrefix: String

    /// Whether this button is included in the presence payload.
    @Binding var isEnabled: Bool

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s3) {
            ToggleSettingRow(
                title: title,
                subtitle: isEnabled
                    ? "Shown on your Discord profile."
                    : "Hidden from your Discord profile.",
                isOn: $isEnabled,
                accessibilityIdentifier: "\(accessibilityPrefix)Toggle"
            )

            urlPreview
        }
    }

    // MARK: - Helpers

    /// Opacity of the URL line while this button is off: dimmed enough to
    /// read as inactive, still legible.
    private static let disabledOpacity = 0.6

    /// The URL line under the toggle. When a real URL is resolved it renders as a
    /// clickable ``Link`` so the user can open and preview it; otherwise it falls
    /// back to a plain-language placeholder.
    @ViewBuilder
    private var urlPreview: some View {
        Group {
            if let url = resolvedURL, !url.isEmpty, let destination = URL(string: url) {
                Link(destination: destination) {
                    urlText(url)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(title): \(url)")
                .accessibilityIdentifier("\(accessibilityPrefix)Link")
            } else {
                placeholderText
            }
        }
        .opacity(isEnabled ? 1.0 : Self.disabledOpacity)
    }

    /// Single-line, middle-truncated monospaced URL; the full URL is in the
    /// tooltip. Monospace stays because this is a literal address.
    private func urlText(_ url: String) -> some View {
        Text(url)
            .font(.system(size: DSFont.Size.xs, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(url)
    }

    /// What shows before a song has resolved a link: a sentence, so it reads
    /// in the proportional face and wraps instead of truncating mid-word.
    private var placeholderText: some View {
        Text("Link fills in once a song starts.")
            .font(.system(size: DSFont.Size.sm))
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Preview

#Preview("Enabled") {
    DiscordButtonConfigRow(
        title: "Apple Music link",
        resolvedURL: "https://music.apple.com/us/album/example/123?i=456",
        accessibilityPrefix: "discordButton1Preview",
        isEnabled: .constant(true)
    )
    .padding()
    .frame(width: 480)
}

#Preview("Disabled") {
    DiscordButtonConfigRow(
        title: "Apple Music link",
        resolvedURL: nil,
        accessibilityPrefix: "discordButton1Preview",
        isEnabled: .constant(false)
    )
    .padding()
    .frame(width: 480)
}
