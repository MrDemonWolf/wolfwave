//
//  OnboardingChatPreview.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// The Twitch step's example: a viewer types `!song` and the account the
/// streamer connects replies with the exact text the app sends.
///
/// The reply is shown as a threaded reply ("Replying to @viewer: !song" above
/// it), because the bot answers with `replyTo:` and Twitch renders it that way.
/// The default reply comes from `StringFormatting.songReply` through
/// `OnboardingSample`, so it can never drift from what chat receives.
///
/// Usernames stay `.primary`: Twitch purple falls under 4.5:1 on the dark
/// surface. The surface is the text background color, which matches Twitch
/// chat's own light (white) and dark (near-black) themes. About 79pt tall.
struct OnboardingChatPreview: View {

    // MARK: - Properties

    /// The viewer who sends the command.
    var viewerName: String = OnboardingSample.viewerName
    /// The command the viewer types.
    var command: String = "!song"
    /// The account that replies; a placeholder, never the user's real channel.
    var channelName: String = OnboardingSample.channelName
    /// The reply text, exactly as chat receives it.
    var reply: String = OnboardingSample.songReply

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s2) {
            message(from: viewerName, text: command)

            VStack(alignment: .leading, spacing: DSSpace.s0) {
                HStack(spacing: DSSpace.s1) {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.system(size: DSFont.Size.xs))
                    Text("Replying to @\(viewerName): \(command)")
                        .lineLimit(1)
                }
                .font(.system(size: DSFont.Size.sm))
                .foregroundStyle(.secondary)

                message(from: channelName, text: reply)
            }
        }
        .padding(DSSpace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DSRadius.lg2, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DSRadius.lg2, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 1)
        )
    }

    // MARK: - Message

    /// One chat line: the sender's name in bold, then ": " and the text.
    private func message(from name: String, text: String) -> some View {
        Text("\(Text(name).bold()): \(text)")
            .font(.system(size: DSFont.Size.base))
            .foregroundStyle(.primary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Preview

#Preview("Light") {
    OnboardingChatPreview()
        .frame(width: DSDimension.Onboarding.contentMaxWidth)
        .padding(DSSpace.s8)
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    OnboardingChatPreview()
        .frame(width: DSDimension.Onboarding.contentMaxWidth)
        .padding(DSSpace.s8)
        .preferredColorScheme(.dark)
}

#Preview("Paused reply") {
    OnboardingChatPreview(
        reply: StringFormatting.songReply(
            title: OnboardingSample.title,
            artist: OnboardingSample.artist,
            isPaused: true
        )
    )
    .frame(width: DSDimension.Onboarding.contentMaxWidth)
    .padding(DSSpace.s8)
}
