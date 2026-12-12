//
//  OnboardingAlertPreview.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI
import UserNotifications

/// The Alerts step's example: a macOS notification banner built from the real
/// song-change content (`NotificationService.makeSongChangeContent`), so the
/// example reads exactly like the banner the app posts.
///
/// App icon, then title and time, the track, and "artist · album", with the
/// album-art thumbnail the song-change banner attaches. An offset shadow gives
/// it depth; no decorative glass. 360pt wide at most, centered by the caller.
/// About 72pt tall.
struct OnboardingAlertPreview: View {

    // MARK: - Properties

    /// Banner title ("Now Playing").
    let title: String
    /// Banner subtitle (the track).
    let subtitle: String
    /// Banner body ("artist · album"). Named `bodyText` because `body` is the
    /// view's content; the initializers still take it as `body:`.
    let bodyText: String

    /// The time label macOS shows on a banner that just arrived.
    static let timestamp = "now"
    /// Widest the banner draws, close to a real macOS banner.
    static let maxWidth: CGFloat = 360

    /// Edge of the app icon.
    private static let iconSize: CGFloat = 32
    /// Edge of the album-art thumbnail.
    private static let artSize: CGFloat = 36

    // MARK: - Init

    /// Builds the banner from plain strings.
    init(title: String, subtitle: String, body: String) {
        self.title = title
        self.subtitle = subtitle
        self.bodyText = body
    }

    /// Builds the banner from notification content, copying its title,
    /// subtitle, and body unchanged.
    init(content: UNNotificationContent) {
        self.init(title: content.title, subtitle: content.subtitle, body: content.body)
    }

    // MARK: - Body

    var body: some View {
        HStack(alignment: .top, spacing: DSSpace.s4) {
            Image(nsImage: appIcon)
                .resizable()
                .frame(width: Self.iconSize, height: Self.iconSize)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DSSpace.s0) {
                HStack {
                    Text(title)
                        .font(.system(size: DSFont.Size.base, weight: .bold))
                        .lineLimit(1)
                    Spacer(minLength: DSSpace.s2)
                    Text(Self.timestamp)
                        .font(.system(size: DSFont.Size.sm))
                        .foregroundStyle(.secondary)
                }
                Text(subtitle)
                    .font(.system(size: DSFont.Size.base, weight: .semibold))
                    .lineLimit(1)
                Text(bodyText)
                    .font(.system(size: DSFont.Size.base))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            // The song-change banner attaches the album art.
            AlbumArtView(size: Self.artSize)
        }
        .padding(DSSpace.s4)
        .frame(maxWidth: Self.maxWidth)
        .background(
            RoundedRectangle(cornerRadius: DSRadius.x2xl, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DSRadius.x2xl, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.12), radius: 12, x: 0, y: 4)
    }

    // MARK: - Private Helpers

    /// WolfWave's own icon, as the real banner shows it. Falls back to the
    /// named application icon, then an empty image, rather than trapping.
    private var appIcon: NSImage {
        NSApplication.shared.applicationIconImage
            ?? NSImage(named: NSImage.applicationIconName)
            ?? NSImage()
    }
}

// MARK: - Preview

#Preview("Light") {
    OnboardingAlertPreview(content: OnboardingSample.alertContent)
        .frame(width: DSDimension.Onboarding.contentMaxWidth)
        .padding(DSSpace.s8)
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    OnboardingAlertPreview(content: OnboardingSample.alertContent)
        .frame(width: DSDimension.Onboarding.contentMaxWidth)
        .padding(DSSpace.s8)
        .preferredColorScheme(.dark)
}
